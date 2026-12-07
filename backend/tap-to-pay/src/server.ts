import 'dotenv/config';
import Fastify, { FastifyRequest } from 'fastify';
import cors from '@fastify/cors';
import helmet from '@fastify/helmet';
import rateLimit from '@fastify/rate-limit';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { z } from 'zod';
import { createHmac, timingSafeEqual } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { Prisma, PrismaClient } from '../generated/client';
import { getPaymentProvider } from './provider';

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().min(1).max(65535).default(4100),
  HOST: z.string().default('127.0.0.1'),
  DATABASE_URL: z.string().min(1),
  JWT_SECRET: z.string().min(32),
  PAYMENT_PROVIDER: z.string().default('mock'),
  MOCK_WEBHOOK_SECRET: z.string().min(24).optional(),
  APP_ORIGIN: z.string().url().default('http://localhost:4100'),
});

const env = envSchema.parse(process.env);
if (env.NODE_ENV === 'production' && env.PAYMENT_PROVIDER === 'mock') {
  throw new Error('Refusing to start production with PAYMENT_PROVIDER=mock.');
}

const prisma = new PrismaClient();
const provider = getPaymentProvider(env.PAYMENT_PROVIDER);
if (env.NODE_ENV === 'production' && provider.name === 'unconfigured') {
  throw new Error('Production cannot start until a licensed payment-partner adapter is implemented.');
}
const app = Fastify({ logger: true, bodyLimit: 64 * 1024, trustProxy: env.NODE_ENV === 'production' });

type SessionClaims = { sub: string; merchantId: string; role: 'OWNER' | 'MANAGER' | 'CASHIER' };
declare module 'fastify' {
  interface FastifyRequest {
    session?: SessionClaims;
    rawJsonBody?: Buffer;
  }
}

app.addContentTypeParser('application/json', { parseAs: 'buffer' }, (request, body, done) => {
  request.rawJsonBody = body as Buffer;
  try {
    done(null, JSON.parse((body as Buffer).toString('utf8')));
  } catch (error) {
    done(error as Error, undefined);
  }
});

app.register(helmet, { contentSecurityPolicy: false });
app.register(cors, { origin: env.APP_ORIGIN, credentials: true });
app.register(rateLimit, { max: 120, timeWindow: '1 minute' });

const errorReply = (statusCode: number, message: string) => ({ statusCode, error: message });
const sendError = (error: unknown, reply: { code: (n: number) => { send: (v: unknown) => unknown } }) => {
  if (error instanceof z.ZodError) return reply.code(400).send({ ...errorReply(400, 'Invalid request data'), details: error.flatten() });
  if (error instanceof Prisma.PrismaClientKnownRequestError && error.code === 'P2002') return reply.code(409).send(errorReply(409, 'This request has already been processed'));
  if (error instanceof Error && error.message.includes('has not been configured')) return reply.code(503).send(errorReply(503, 'Payment partner integration is not configured'));
  app.log.error(error);
  return reply.code(500).send(errorReply(500, 'Internal server error'));
};

const signToken = (claims: SessionClaims) => jwt.sign(claims, env.JWT_SECRET, { expiresIn: '30m', issuer: 'merchant-api', audience: 'merchant-app' });

async function authenticate(request: FastifyRequest, reply: any): Promise<void> {
  const header = request.headers.authorization;
  const token = header?.startsWith('Bearer ') ? header.slice(7) : '';
  try {
    request.session = jwt.verify(token, env.JWT_SECRET, { issuer: 'merchant-api', audience: 'merchant-app' }) as SessionClaims;
    const user = await prisma.staffUser.findFirst({ where: { id: request.session.sub, merchantId: request.session.merchantId, disabledAt: null } });
    if (!user) throw new Error('Inactive account');
    request.session.role = user.role;
  } catch {
    reply.code(401).send(errorReply(401, 'Sign in required'));
  }
}

function requireRole(...roles: SessionClaims['role'][]) {
  return async (request: FastifyRequest, reply: any) => {
    if (!request.session || !roles.includes(request.session.role)) return reply.code(403).send(errorReply(403, 'You do not have permission to do this'));
  };
}

function audit(request: FastifyRequest, action: string, resource?: string, metadata?: Prisma.InputJsonValue) {
  if (!request.session) return Promise.resolve();
  return prisma.auditLog.create({ data: {
    merchantId: request.session.merchantId,
    userId: request.session.sub,
    action,
    resource,
    metadata,
    ipAddress: request.ip,
  } });
}

const money = (kobo: bigint) => ({ amountKobo: kobo.toString(), amountNaira: Number(kobo) / 100, currency: 'NGN' as const });
const listQuery = z.object({ limit: z.coerce.number().int().min(1).max(100).default(25), cursor: z.string().uuid().optional() });

app.get('/health', async () => ({ status: 'ok', service: 'nigeria-merchant-payments-api', provider: provider.name }));

app.post('/v1/auth/register', async (request, reply) => {
  try {
    const input = z.object({ businessName: z.string().trim().min(2).max(120), fullName: z.string().trim().min(2).max(100), email: z.string().trim().email().max(254).transform(v => v.toLowerCase()), phone: z.string().trim().max(32).optional(), password: z.string().min(12).max(128) }).parse(request.body);
    const passwordHash = await bcrypt.hash(input.password, 12);
    const merchant = await prisma.merchant.create({ data: {
      businessName: input.businessName,
      email: input.email,
      phone: input.phone,
      users: { create: { fullName: input.fullName, email: input.email, passwordHash, role: 'OWNER' } },
    }, include: { users: true } });
    const user = merchant.users[0];
    const token = signToken({ sub: user.id, merchantId: merchant.id, role: user.role });
    await prisma.auditLog.create({ data: { merchantId: merchant.id, userId: user.id, action: 'merchant.registered', ipAddress: request.ip } });
    return reply.code(201).send({ token, user: { id: user.id, fullName: user.fullName, email: user.email, role: user.role }, merchant: { id: merchant.id, businessName: merchant.businessName, status: merchant.status, currency: 'NGN' } });
  } catch (error) { return sendError(error, reply); }
});

app.post('/v1/auth/login', async (request, reply) => {
  try {
    const input = z.object({ email: z.string().email().transform(v => v.toLowerCase()), password: z.string().min(1).max(128) }).parse(request.body);
    const user = await prisma.staffUser.findUnique({ where: { email: input.email }, include: { merchant: true } });
    if (!user || user.disabledAt || !(await bcrypt.compare(input.password, user.passwordHash))) return reply.code(401).send(errorReply(401, 'Email or password is incorrect'));
    const token = signToken({ sub: user.id, merchantId: user.merchantId, role: user.role });
    await prisma.auditLog.create({ data: { merchantId: user.merchantId, userId: user.id, action: 'auth.login', ipAddress: request.ip } });
    return reply.send({ token, user: { id: user.id, fullName: user.fullName, email: user.email, role: user.role }, merchant: { id: user.merchant.id, businessName: user.merchant.businessName, status: user.merchant.status, currency: 'NGN' } });
  } catch (error) { return sendError(error, reply); }
});

app.get('/v1/me', { preHandler: authenticate }, async (request, reply) => {
  try {
    const user = await prisma.staffUser.findUniqueOrThrow({ where: { id: request.session!.sub }, include: { merchant: true } });
    return { user: { id: user.id, fullName: user.fullName, email: user.email, role: user.role }, merchant: { id: user.merchant.id, businessName: user.merchant.businessName, status: user.merchant.status, currency: 'NGN' }, mode: provider.name };
  } catch (error) { return sendError(error, reply); }
});

app.post('/v1/payments', { preHandler: [authenticate, requireRole('OWNER', 'MANAGER', 'CASHIER')] }, async (request, reply) => {
  try {
    const input = z.object({ amountKobo: z.number().int().min(100).max(100_000_000_00), description: z.string().trim().max(140).optional(), idempotencyKey: z.string().uuid() }).parse(request.body);
    const merchantId = request.session!.merchantId;
    const merchant = await prisma.merchant.findUniqueOrThrow({ where: { id: merchantId } });
    if (provider.name !== 'mock' && merchant.status !== 'APPROVED') return reply.code(403).send(errorReply(403, 'Your payment partner must approve this business before live payments can be accepted'));
    const existing = await prisma.payment.findUnique({ where: { merchantId_idempotencyKey: { merchantId, idempotencyKey: input.idempotencyKey } } });
    if (existing) {
      if (existing.amountKobo !== BigInt(input.amountKobo)) return reply.code(409).send(errorReply(409, 'This idempotency key was already used with a different amount'));
      let existingPayment = existing;
      let clientSession: Record<string, string> | null = null;
      // Reusing the same key lets a provider recover the same pending SDK session
      // after a network interruption, rather than starting a second charge.
      if (existing.status === 'PROCESSING') {
        const resumed = await provider.createPayment({ paymentId: existing.id, merchantId, amountKobo: existing.amountKobo, currency: 'NGN', description: existing.description ?? undefined, idempotencyKey: input.idempotencyKey });
        clientSession = resumed.clientSession ?? null;
      existingPayment = await prisma.payment.update({ where: { id: existing.id }, data: { providerPaymentId: resumed.providerPaymentId, status: resumed.status.toUpperCase() as 'PROCESSING' | 'SUCCEEDED' | 'DECLINED' | 'REVERSED' | 'REFUNDED' | 'UNKNOWN', safeCardLabel: resumed.safeCardLabel, failureCode: resumed.failureCode, succeededAt: resumed.status === 'succeeded' ? new Date() : undefined } });
      }
      return reply.code(200).send({ payment: { id: existingPayment.id, ...money(existingPayment.amountKobo), status: existingPayment.status.toLowerCase(), providerReference: existingPayment.providerPaymentId, createdAt: existingPayment.createdAt, safeCardLabel: existingPayment.safeCardLabel }, clientSession });
    }

    const payment = await prisma.payment.create({ data: { merchantId, provider: provider.name, idempotencyKey: input.idempotencyKey, amountKobo: BigInt(input.amountKobo), description: input.description, status: 'PROCESSING' } });
    const result = await provider.createPayment({ paymentId: payment.id, merchantId, amountKobo: payment.amountKobo, currency: 'NGN', description: input.description, idempotencyKey: input.idempotencyKey });
    const updated = await prisma.payment.update({ where: { id: payment.id }, data: { providerPaymentId: result.providerPaymentId, status: result.status.toUpperCase() as 'PROCESSING' | 'SUCCEEDED' | 'DECLINED' | 'REVERSED' | 'REFUNDED' | 'UNKNOWN', safeCardLabel: result.safeCardLabel, failureCode: result.failureCode, succeededAt: result.status === 'succeeded' ? new Date() : null } });
    await audit(request, 'payment.created', updated.id, { status: updated.status, amountKobo: updated.amountKobo.toString() });
    return reply.code(201).send({ payment: { id: updated.id, ...money(updated.amountKobo), status: updated.status.toLowerCase(), providerReference: updated.providerPaymentId, createdAt: updated.createdAt, safeCardLabel: updated.safeCardLabel }, clientSession: result.clientSession ?? null });
  } catch (error) { return sendError(error, reply); }
});

app.get('/v1/payments', { preHandler: authenticate }, async (request, reply) => {
  try {
    const query = listQuery.parse(request.query);
    const rows = await prisma.payment.findMany({ where: { merchantId: request.session!.merchantId }, orderBy: { createdAt: 'desc' }, take: query.limit + 1, ...(query.cursor ? { skip: 1, cursor: { id: query.cursor } } : {}) });
    const hasMore = rows.length > query.limit;
    const items = rows.slice(0, query.limit);
    return { items: items.map(p => ({ id: p.id, ...money(p.amountKobo), status: p.status.toLowerCase(), description: p.description, safeCardLabel: p.safeCardLabel, createdAt: p.createdAt })), nextCursor: hasMore ? items[items.length - 1]?.id : null };
  } catch (error) { return sendError(error, reply); }
});

app.get('/v1/payments/:paymentId', { preHandler: authenticate }, async (request, reply) => {
  try {
    const { paymentId } = z.object({ paymentId: z.string().uuid() }).parse(request.params);
    let payment = await prisma.payment.findFirst({ where: { id: paymentId, merchantId: request.session!.merchantId } });
    if (!payment) return reply.code(404).send(errorReply(404, 'Payment not found'));
    const statusIsStale = Date.now() - payment.updatedAt.getTime() >= 10_000;
    if (['PROCESSING', 'UNKNOWN'].includes(payment.status) && payment.providerPaymentId && statusIsStale) {
      try {
        const status = await provider.getPaymentStatus(payment.providerPaymentId);
        payment = await prisma.payment.update({ where: { id: payment.id }, data: { status: status.status.toUpperCase() as 'PROCESSING' | 'SUCCEEDED' | 'DECLINED' | 'REVERSED' | 'REFUNDED' | 'UNKNOWN', safeCardLabel: status.safeCardLabel ?? payment.safeCardLabel, failureCode: status.failureCode, succeededAt: status.status === 'succeeded' ? new Date() : payment.succeededAt } });
      } catch (error) {
        app.log.warn({ error, paymentId }, 'Payment status refresh failed; returning last stored status');
      }
    }
    return { payment: { id: payment.id, ...money(payment.amountKobo), status: payment.status.toLowerCase(), description: payment.description, createdAt: payment.createdAt, updatedAt: payment.updatedAt } };
  } catch (error) { return sendError(error, reply); }
});

app.post('/v1/payments/:paymentId/refunds', { preHandler: [authenticate, requireRole('OWNER', 'MANAGER')] }, async (request, reply) => {
  try {
    const { paymentId } = z.object({ paymentId: z.string().uuid() }).parse(request.params);
    const input = z.object({ amountKobo: z.number().int().positive().optional(), reason: z.string().trim().max(140).optional(), idempotencyKey: z.string().uuid() }).parse(request.body);
    const merchantId = request.session!.merchantId;
    const reservation = await prisma.$transaction(async tx => {
      await tx.$queryRaw`SELECT "id" FROM "Payment" WHERE "id" = ${paymentId} FOR UPDATE`;
      const payment = await tx.payment.findFirst({ where: { id: paymentId, merchantId } });
      if (!payment) return { kind: 'not_found' as const };
      const prior = await tx.refund.findUnique({ where: { merchantId_idempotencyKey: { merchantId, idempotencyKey: input.idempotencyKey } } });
      if (prior && prior.paymentId !== paymentId) return { kind: 'key_conflict' as const };
      if (prior && input.amountKobo !== undefined && prior.amountKobo !== BigInt(input.amountKobo)) return { kind: 'key_conflict' as const };
      if (prior) return { kind: 'existing' as const, payment, refund: prior };
      if (!['SUCCEEDED', 'REFUND_PENDING'].includes(payment.status) || !payment.providerPaymentId) return { kind: 'ineligible' as const };
      const alreadyReserved = await tx.refund.aggregate({ where: { paymentId, status: { in: ['PENDING', 'SUCCEEDED'] } }, _sum: { amountKobo: true } });
      const amountKobo = BigInt(input.amountKobo ?? Number(payment.amountKobo));
      if (amountKobo + (alreadyReserved._sum.amountKobo ?? 0n) > payment.amountKobo) return { kind: 'exceeds' as const };
      const refund = await tx.refund.create({ data: { merchantId, paymentId, idempotencyKey: input.idempotencyKey, amountKobo, reason: input.reason, status: 'PENDING' } });
      return { kind: 'reserved' as const, payment, refund };
    });
    if (reservation.kind === 'not_found') return reply.code(404).send(errorReply(404, 'Payment not found'));
    if (reservation.kind === 'key_conflict') return reply.code(409).send(errorReply(409, 'This idempotency key was already used for another payment'));
    if (reservation.kind === 'ineligible') return reply.code(409).send(errorReply(409, 'Only successful payments can be refunded'));
    if (reservation.kind === 'exceeds') return reply.code(409).send(errorReply(409, 'Refund amount exceeds the remaining payment amount'));
    if (reservation.kind === 'existing' && reservation.refund.status !== 'PENDING') return { refund: { id: reservation.refund.id, ...money(reservation.refund.amountKobo), status: reservation.refund.status.toLowerCase() } };

    const { payment, refund } = reservation;
    const result = await provider.refund({ refundId: refund.id, providerPaymentId: payment.providerPaymentId!, amountKobo: refund.amountKobo, idempotencyKey: input.idempotencyKey, reason: refund.reason ?? undefined });
    const updated = await prisma.refund.update({ where: { id: refund.id }, data: { providerRefundId: result.providerRefundId, status: result.status === 'succeeded' ? 'SUCCEEDED' : 'PENDING' } });
    if (updated.status === 'SUCCEEDED') {
      const totals = await prisma.refund.aggregate({ where: { paymentId, status: 'SUCCEEDED' }, _sum: { amountKobo: true } });
      const pending = await prisma.refund.count({ where: { paymentId, status: 'PENDING' } });
      const totalSucceeded = totals._sum.amountKobo ?? 0n;
      if (totalSucceeded >= payment.amountKobo) await prisma.payment.update({ where: { id: payment.id }, data: { status: 'REFUNDED' } });
      else if (pending > 0 || totalSucceeded > 0n) await prisma.payment.update({ where: { id: payment.id }, data: { status: 'REFUND_PENDING' } });
    }
    await audit(request, 'payment.refund_requested', refund.id, { status: updated.status, amountKobo: refund.amountKobo.toString() });
    return reply.code(201).send({ refund: { id: updated.id, ...money(updated.amountKobo), status: updated.status.toLowerCase() } });
  } catch (error) { return sendError(error, reply); }
});

app.get('/v1/refunds', { preHandler: authenticate }, async (request, reply) => {
  try {
    const query = listQuery.parse(request.query);
    const rows = await prisma.refund.findMany({ where: { merchantId: request.session!.merchantId }, orderBy: { createdAt: 'desc' }, take: query.limit, include: { payment: { select: { id: true } } } });
    return { items: rows.map(r => ({ id: r.id, paymentId: r.paymentId, ...money(r.amountKobo), status: r.status.toLowerCase(), reason: r.reason, createdAt: r.createdAt })) };
  } catch (error) { return sendError(error, reply); }
});

app.get('/v1/payouts', { preHandler: authenticate }, async (request, reply) => {
  try {
    const query = listQuery.parse(request.query);
    const rows = await prisma.payout.findMany({ where: { merchantId: request.session!.merchantId }, orderBy: { createdAt: 'desc' }, take: query.limit });
    return { items: rows.map(p => ({ id: p.id, ...money(p.amountKobo), status: p.status.toLowerCase(), expectedAt: p.expectedAt, paidAt: p.paidAt, createdAt: p.createdAt })) };
  } catch (error) { return sendError(error, reply); }
});

// Partner webhook contract: adapter must map partner event IDs and statuses before activation.
app.post('/v1/webhooks/:providerName', async (request, reply) => {
  try {
    const { providerName } = z.object({ providerName: z.string().regex(/^[a-z0-9_-]{2,40}$/) }).parse(request.params);
    if (!env.MOCK_WEBHOOK_SECRET || providerName !== 'mock') return reply.code(404).send(errorReply(404, 'Webhook provider is not configured'));
    const provided = request.headers['x-provider-signature'];
    const signature = Array.isArray(provided) ? provided[0] : provided;
    if (!signature || !request.rawJsonBody) return reply.code(401).send(errorReply(401, 'Invalid webhook signature'));
    const expected = createHmac('sha256', env.MOCK_WEBHOOK_SECRET).update(request.rawJsonBody).digest();
    let supplied: Buffer;
    try { supplied = Buffer.from(signature.replace(/^sha256=/, ''), 'hex'); } catch { return reply.code(401).send(errorReply(401, 'Invalid webhook signature')); }
    if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) return reply.code(401).send(errorReply(401, 'Invalid webhook signature'));
    const event = z.object({
      eventId: z.string().min(1).max(200),
      type: z.string().min(1).max(80),
      resourceType: z.enum(['payment', 'refund']),
      resourceId: z.string().min(1).max(200),
      status: z.enum(['processing', 'succeeded', 'declined', 'reversed', 'refunded', 'unknown', 'pending', 'failed']),
    }).superRefine((value, context) => {
      const paymentStatuses = ['processing', 'succeeded', 'declined', 'reversed', 'refunded', 'unknown'];
      const refundStatuses = ['pending', 'succeeded', 'failed'];
      if (value.resourceType === 'payment' && !paymentStatuses.includes(value.status)) context.addIssue({ code: z.ZodIssueCode.custom, path: ['status'], message: 'Invalid payment status' });
      if (value.resourceType === 'refund' && !refundStatuses.includes(value.status)) context.addIssue({ code: z.ZodIssueCode.custom, path: ['status'], message: 'Invalid refund status' });
    }).parse(request.body);
    const prior = await prisma.webhookEvent.findUnique({ where: { provider_eventId: { provider: providerName, eventId: event.eventId } } });
    if (prior?.processedAt) return reply.code(200).send({ received: true, duplicate: true });
    const stored = prior ?? await prisma.webhookEvent.create({ data: { provider: providerName, eventId: event.eventId, eventType: event.type, payload: event } });
    if (event.resourceType === 'payment') {
      const payment = await prisma.payment.findFirst({ where: { provider: providerName, OR: [{ id: event.resourceId }, { providerPaymentId: event.resourceId }] } });
      if (payment) {
        await prisma.payment.update({ where: { id: payment.id }, data: { status: event.status.toUpperCase() as 'PROCESSING' | 'SUCCEEDED' | 'DECLINED' | 'REVERSED' | 'REFUNDED' | 'UNKNOWN', succeededAt: event.status === 'succeeded' ? new Date() : undefined } });
      }
    } else {
      const refund = await prisma.refund.findFirst({ where: { OR: [{ id: event.resourceId }, { providerRefundId: event.resourceId }], payment: { provider: providerName } }, include: { payment: true } });
      if (refund) {
        const refundStatus = event.status === 'succeeded' ? 'SUCCEEDED' : event.status === 'failed' ? 'FAILED' : 'PENDING';
        await prisma.refund.update({ where: { id: refund.id }, data: { status: refundStatus } });
        const totals = await prisma.refund.aggregate({ where: { paymentId: refund.paymentId, status: 'SUCCEEDED' }, _sum: { amountKobo: true } });
        const refunded = totals._sum.amountKobo ?? 0n;
        if (refunded >= refund.payment.amountKobo) await prisma.payment.update({ where: { id: refund.paymentId }, data: { status: 'REFUNDED' } });
        else if (refunded > 0n) await prisma.payment.update({ where: { id: refund.paymentId }, data: { status: 'REFUND_PENDING' } });
      }
    }
    await prisma.webhookEvent.update({ where: { id: stored.id }, data: { processedAt: new Date() } });
    return reply.code(200).send({ received: true });
  } catch (error) { return sendError(error, reply); }
});

app.get('/', async (_request, reply) => {
  try {
    const page = await readFile(resolve(process.cwd(), '../../tap-to-pay-prototype/index.html'), 'utf8');
    return reply.type('text/html; charset=utf-8').send(page);
  } catch {
    return reply.type('text/plain').send('Merchant app UI not found. Open tap-to-pay-prototype/index.html.');
  }
});

app.setNotFoundHandler((_request, reply) => reply.code(404).send(errorReply(404, 'Route not found')));
app.setErrorHandler((error, _request, reply) => {
  app.log.error(error);
  reply.code(500).send(errorReply(500, 'Internal server error'));
});

const close = async () => { await app.close(); await prisma.$disconnect(); process.exit(0); };
process.on('SIGINT', close);
process.on('SIGTERM', close);

app.listen({ port: env.PORT, host: env.HOST }).catch(async error => {
  app.log.error(error);
  await prisma.$disconnect();
  process.exit(1);
});

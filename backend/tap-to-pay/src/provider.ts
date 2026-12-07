export type PartnerPaymentStatus = 'processing' | 'succeeded' | 'declined' | 'reversed' | 'refunded' | 'unknown';

export interface PaymentRequest {
  paymentId: string;
  merchantId: string;
  amountKobo: bigint;
  currency: 'NGN';
  description?: string;
  idempotencyKey: string;
}

export interface PaymentResult {
  providerPaymentId: string;
  status: PartnerPaymentStatus;
  safeCardLabel?: string;
  failureCode?: string;
  /** Opaque partner-issued values required by its native SoftPOS SDK only. */
  clientSession?: Record<string, string>;
}

export interface RefundRequest {
  refundId: string;
  providerPaymentId: string;
  amountKobo: bigint;
  idempotencyKey: string;
  reason?: string;
}

export interface PaymentProvider {
  readonly name: string;
  /** Creates a partner acceptance request; it must not collect card data here. */
  createPayment(request: PaymentRequest): Promise<PaymentResult>;
  /** Retrieves authoritative state server-to-server if partner webhooks are delayed or unavailable. */
  getPaymentStatus(providerPaymentId: string): Promise<PaymentResult>;
  refund(request: RefundRequest): Promise<{ providerRefundId: string; status: 'succeeded' | 'pending' }>;
}

/** Local-only simulation. It never contacts a payment network or moves money. */
export class MockPaymentProvider implements PaymentProvider {
  readonly name = 'mock';

  async createPayment(request: PaymentRequest): Promise<PaymentResult> {
    return {
      providerPaymentId: `demo_${request.paymentId}`,
      status: 'succeeded',
      safeCardLabel: 'Demo card',
    };
  }

  async getPaymentStatus(providerPaymentId: string): Promise<PaymentResult> {
    return { providerPaymentId, status: 'succeeded', safeCardLabel: 'Demo card' };
  }

  async refund(request: RefundRequest): Promise<{ providerRefundId: string; status: 'succeeded' }> {
    return { providerRefundId: `demo_refund_${request.refundId}`, status: 'succeeded' };
  }
}

/** Deliberately fails closed until the acquiring partner's contract and SDK/API are known. */
export class PartnerNotConfiguredProvider implements PaymentProvider {
  readonly name = 'unconfigured';

  async createPayment(): Promise<never> {
    throw new Error('The licensed payment partner has not been configured.');
  }

  async refund(): Promise<never> {
    throw new Error('The licensed payment partner has not been configured.');
  }

  async getPaymentStatus(): Promise<never> {
    throw new Error('The licensed payment partner has not been configured.');
  }
}

export function getPaymentProvider(mode: string): PaymentProvider {
  if (mode === 'mock') return new MockPaymentProvider();
  return new PartnerNotConfiguredProvider();
}

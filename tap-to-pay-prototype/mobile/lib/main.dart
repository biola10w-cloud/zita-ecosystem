import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'services/tap_to_pay_bridge.dart';
import 'services/tapdesk_api.dart';

const _green = Color(0xFF126B4A);
final _naira = NumberFormat.currency(locale: 'en_NG', name: 'NGN', symbol: '₦', decimalDigits: 0);

void main() => runApp(const TapDeskApp());

class TapDeskApp extends StatelessWidget {
  const TapDeskApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'TapDesk Merchant',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: _green),
          scaffoldBackgroundColor: const Color(0xFFF6F7F4),
          useMaterial3: true,
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        home: MerchantRoot(api: TapDeskApi(), tapToPay: TapToPayBridge()),
      );
}

class MerchantRoot extends StatefulWidget {
  const MerchantRoot({super.key, required this.api, required this.tapToPay});
  final TapDeskApi api;
  final TapToPayBridge tapToPay;
  @override
  State<MerchantRoot> createState() => _MerchantRootState();
}

class _MerchantRootState extends State<MerchantRoot> {
  Map<String, dynamic>? _session;
  bool _loading = true;
  bool _demo = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      if (await widget.api.token != null) _session = await widget.api.me();
    } catch (_) {
      await widget.api.clearSession();
    }
    if (mounted) setState(() => _loading = false);
  }

  void _signedIn(Map<String, dynamic> session) => setState(() {
        _session = session;
        _demo = false;
      });

  void _openDemo() => setState(() {
        _demo = true;
        _session = {
          'user': {'fullName': 'Demo Merchant', 'email': 'demo@example.com'},
          'merchant': {'businessName': 'Demo Business', 'status': 'PENDING_PARTNER_REVIEW'},
        };
      });

  Future<void> _signOut() async {
    await widget.api.clearSession();
    if (mounted) setState(() { _session = null; _demo = false; });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_session == null) return AuthScreen(api: widget.api, onSignedIn: _signedIn, onDemo: _openDemo);
    return MerchantHome(
      api: widget.api,
      bridge: widget.tapToPay,
      session: _session!,
      demo: _demo,
      onSignOut: _signOut,
    );
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.api, required this.onSignedIn, required this.onDemo});
  final TapDeskApi api;
  final ValueChanged<Map<String, dynamic>> onSignedIn;
  final VoidCallback onDemo;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _business = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false, _busy = false;
  String? _error;

  @override
  void dispose() { _business.dispose(); _name.dispose(); _email.dispose(); _password.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = _register
          ? await widget.api.register(businessName: _business.text.trim(), fullName: _name.text.trim(), email: _email.text.trim(), password: _password.text)
          : await widget.api.login(email: _email.text.trim(), password: _password.text);
      widget.onSignedIn(result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(24), child: Form(
            key: _form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _Brand(), const SizedBox(height: 28),
              Text(_register ? 'Create your business account' : 'Welcome back', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8), Text(_register ? 'Your payment partner will review your business before live payments.' : 'Sign in to manage your business payments.'),
              if (_error != null) ...[const SizedBox(height: 14), _ErrorBox(_error!)],
              if (_register) ...[
                const SizedBox(height: 18), _field(_business, 'Business name', required: true),
                const SizedBox(height: 12), _field(_name, 'Your name', required: true),
              ],
              const SizedBox(height: 18), _field(_email, 'Email address', required: true, email: true),
              const SizedBox(height: 12), _field(_password, 'Password', required: true, password: true),
              const SizedBox(height: 18), FilledButton(onPressed: _busy ? null : _submit, child: Padding(padding: const EdgeInsets.all(14), child: Text(_busy ? 'Please wait…' : _register ? 'Create account' : 'Sign in'))),
              TextButton(onPressed: _busy ? null : () => setState(() { _register = !_register; _error = null; }), child: Text(_register ? 'Already have an account? Sign in' : 'Create a merchant account')),
              OutlinedButton(onPressed: widget.onDemo, child: const Text('Explore the demo')),
              const SizedBox(height: 12), const Text('Demo payments are simulated. No money moves.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12)),
            ]),
          ))),
        )))),
      );

  Widget _field(TextEditingController controller, String label, {bool required = false, bool email = false, bool password = false}) => TextFormField(
        controller: controller,
        obscureText: password,
        keyboardType: email ? TextInputType.emailAddress : TextInputType.text,
        textCapitalization: email || password ? TextCapitalization.none : TextCapitalization.words,
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          final v = value?.trim() ?? '';
          if (required && v.isEmpty) return '$label is required';
          if (email && !v.contains('@')) return 'Enter a valid email address';
          if (password && v.length < 12) return 'Use at least 12 characters';
          return null;
        },
      );
}

class MerchantHome extends StatefulWidget {
  const MerchantHome({super.key, required this.api, required this.bridge, required this.session, required this.demo, required this.onSignOut});
  final TapDeskApi api;
  final TapToPayBridge bridge;
  final Map<String, dynamic> session;
  final bool demo;
  final Future<void> Function() onSignOut;
  @override
  State<MerchantHome> createState() => _MerchantHomeState();
}

class _MerchantHomeState extends State<MerchantHome> {
  final _amount = TextEditingController();
  int _tab = 0;
  bool _busy = false;
  String? _notice;
  String? _paymentAttemptKey;
  int? _paymentAttemptAmount;
  List<Map<String, dynamic>> _payments = [], _payouts = [], _refunds = [];
  String get _business => widget.session['merchant']?['businessName'] as String? ?? 'Your business';
  String get _firstName => (widget.session['user']?['fullName'] as String? ?? 'Merchant').split(' ').first;
  bool get _partnerApproved => widget.session['merchant']?['status'] == 'APPROVED';

  @override
  void initState() { super.initState(); _restorePaymentAttempt(); _refresh(); }
  @override
  void dispose() { _amount.dispose(); super.dispose(); }

  Future<void> _refresh() async {
    if (widget.demo) return;
    try {
      final results = await Future.wait([widget.api.payments(), widget.api.payouts(), widget.api.refunds()]);
      if (mounted) setState(() { _payments = results[0]; _payouts = results[1]; _refunds = results[2]; _notice = null; });
    } catch (error) { if (mounted) setState(() => _notice = error.toString()); }
  }

  Future<void> _restorePaymentAttempt() async {
    if (widget.demo) return;
    final attempt = await widget.api.pendingPayment();
    if (!mounted || attempt == null) return;
    setState(() {
      _paymentAttemptKey = attempt['idempotencyKey'] as String?;
      _paymentAttemptAmount = (attempt['amountKobo'] as num?)?.toInt();
      if (_paymentAttemptAmount != null) _amount.text = '${_paymentAttemptAmount! ~/ 100}';
      _notice = 'An earlier payment may still be processing. Check its status before trying another amount.';
    });
  }

  Future<void> _collect() async {
    final naira = int.tryParse(_amount.text.trim());
    if (naira == null || naira < 1) { setState(() => _notice = 'Enter a valid amount in naira.'); return; }
    if (widget.demo) {
      setState(() { _payments.insert(0, {'id': 'demo-${DateTime.now().millisecondsSinceEpoch}', 'amountNaira': naira, 'status': 'succeeded', 'createdAt': DateTime.now().toIso8601String()}); _amount.clear(); _notice = 'Demo only: ${_naira.format(naira)} simulated. No card was read and no money moved.'; });
      return;
    }
    if (!_partnerApproved) { setState(() => _notice = 'Your financial partner must approve your business before payments are enabled.'); return; }
    if (!await widget.bridge.isAvailable()) {
      setState(() => _notice = 'The approved partner SDK is not installed on this build. No payment request was created.');
      return;
    }
    final amountKobo = naira * 100;
    if (_paymentAttemptKey != null && _paymentAttemptAmount != amountKobo) {
      setState(() => _notice = 'A previous payment is unresolved. Retry the same amount to check that payment before starting a new one.');
      return;
    }
    _paymentAttemptAmount = amountKobo;
    _paymentAttemptKey ??= Uuid().v4();
    await widget.api.savePendingPayment(idempotencyKey: _paymentAttemptKey!, amountKobo: amountKobo);
    setState(() { _busy = true; _notice = null; });
    try {
      final created = await widget.api.createPayment(amountKobo: amountKobo, idempotencyKey: _paymentAttemptKey!);
      final payment = created['payment'] as Map<String, dynamic>;
      final initialStatus = payment['status'];
      if (['succeeded', 'declined', 'reversed', 'refunded'].contains(initialStatus)) {
        await _finishPaymentAttempt();
        setState(() => _notice = 'Payment $initialStatus. Confirmed by the financial institution.');
        _amount.clear();
        await _refresh();
        return;
      }
      final session = created['clientSession'];
      if (session is Map<String, dynamic>) {
        final sdkResult = await widget.bridge.startPayment(paymentId: payment['id'] as String, amountKobo: amountKobo, currency: 'NGN', clientSession: session);
        if (sdkResult['result'] == 'unavailable' || sdkResult['result'] == 'error') {
          setState(() => _notice = 'The partner SDK could not start. No payment result has been assumed; check with the financial institution before retrying.');
          await _refresh();
          return;
        }
        setState(() => _notice = 'Payment submitted. Waiting for confirmation from the financial institution…');
        final finalStatusReceived = await _pollStatus(payment['id'] as String);
        if (finalStatusReceived) await _finishPaymentAttempt();
      } else if (payment['status'] == 'succeeded' && payment['providerReference']?.toString().startsWith('demo_') == true) {
        await _finishPaymentAttempt();
        setState(() => _notice = 'Simulation only. No real payment was processed.');
      } else {
        setState(() => _notice = 'Payment status is pending partner confirmation.');
      }
      _amount.clear();
      await _refresh();
    } catch (error) { setState(() => _notice = error.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _finishPaymentAttempt() async {
    _paymentAttemptKey = null;
    _paymentAttemptAmount = null;
    await widget.api.clearPendingPayment();
  }

  Future<bool> _pollStatus(String id) async {
    for (var attempt = 0; attempt < 12; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final result = await widget.api.payment(id);
      final payment = result['payment'] as Map<String, dynamic>;
      final status = payment['status'];
      if (status == 'succeeded' || status == 'declined' || status == 'reversed' || status == 'refunded') {
        if (mounted) setState(() => _notice = 'Payment $status. Confirmed by the financial institution.');
        return true;
      }
    }
    if (mounted) setState(() => _notice = 'Still waiting for the financial institution. Check Activity for the latest status.');
    return false;
  }

  Future<void> _refund(Map<String, dynamic> payment) async {
    final approved = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('Refund this payment?'),
          content: Text('Request a full refund of ${_naira.format((payment['amountNaira'] as num?) ?? 0)} through your financial partner?'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Request refund'))],
        ));
    if (approved != true) return;
    setState(() { _busy = true; _notice = null; });
    try {
      final result = await widget.api.refund(paymentId: payment['id'] as String, idempotencyKey: Uuid().v4());
      setState(() => _notice = 'Refund request ${result['refund']?['status'] ?? 'submitted'}. The financial institution confirms the final status.');
      await _refresh();
    } catch (error) { setState(() => _notice = error.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = ['Collect', 'Activity', 'Payouts', 'Business'];
    return Scaffold(
      appBar: AppBar(title: const _Brand(compact: true), actions: [IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh), tooltip: 'Refresh')]),
      body: SafeArea(child: RefreshIndicator(onRefresh: _refresh, child: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 28), children: [
        if (widget.demo) const _Notice('DEMO MODE · NO REAL PAYMENTS', good: true),
        if (_notice != null) ...[const SizedBox(height: 8), _Notice(_notice!)],
        const SizedBox(height: 12), Text(_business.toUpperCase(), style: Theme.of(context).textTheme.labelMedium?.copyWith(letterSpacing: 1.1, color: Colors.black54)),
              const SizedBox(height: 5), Text('Welcome, $_firstName 👋', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 20), SegmentedButton<int>(segments: [for (var i = 0; i < tabs.length; i++) ButtonSegment(value: i, label: Text(tabs[i]))], selected: {_tab}, showSelectedIcon: false, onSelectionChanged: (v) => setState(() => _tab = v.first)),
        const SizedBox(height: 18), if (_tab == 0) _collectPage(), if (_tab == 1) _activityPage(), if (_tab == 2) _payoutPage(), if (_tab == 3) _businessPage(),
      ]))),
    );
  }

  Widget _collectPage() {
    final today = DateTime.now();
    final todaysPayments = _payments.where((p) {
      final date = DateTime.tryParse(p['createdAt']?.toString() ?? '');
      return date != null && date.toLocal().year == today.year && date.toLocal().month == today.month && date.toLocal().day == today.day;
    });
    final successful = todaysPayments.where((p) => p['status'] == 'succeeded');
    final sum = successful.fold<int>(0, (a, p) => a + ((p['amountNaira'] as num?)?.round() ?? 0));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [const Expanded(child: Text('New payment', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18))), Chip(label: Text(widget.demo ? 'Demo' : 'NGN'))]),
        const Text('Enter the amount for this sale'), const SizedBox(height: 18),
        TextField(controller: _amount, keyboardType: TextInputType.number, decoration: const InputDecoration(prefixText: '₦ ', hintText: '0', labelText: 'Amount in naira')),
        const SizedBox(height: 14), Wrap(spacing: 8, children: [500, 1000, 2000, 5000].map((v) => ActionChip(label: Text(_naira.format(v)), onPressed: () => setState(() => _amount.text = '$v')).toList()),
        const SizedBox(height: 16), FilledButton.icon(onPressed: _busy ? null : _collect, icon: const Icon(Icons.contactless), label: Padding(padding: const EdgeInsets.all(14), child: Text(_busy ? 'Please wait…' : 'Continue to Tap to Pay'))),
        const SizedBox(height: 8), Text(widget.demo ? 'Simulated only · no NFC or money movement' : 'Partner-approved SDK required for card acceptance', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ])),
      const SizedBox(height: 14), _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("Today's summary", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)), const SizedBox(height: 16), Row(children: [Expanded(child: _Metric('Successful', '${successful.length}')), Expanded(child: _Metric("Today's volume", _naira.format(sum)))])])),
      const SizedBox(height: 14), _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Recent payments', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)), const SizedBox(height: 8), ..._paymentRows(_payments.take(4).toList())])),
    ]);
  }

  Widget _activityPage() => _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Payment activity', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)), const SizedBox(height: 10), ..._paymentRows(_payments), if (_refunds.isNotEmpty) ...[const Divider(height: 28), const Text('Refunds', style: TextStyle(fontWeight: FontWeight.w700)), ..._refunds.map((r) => _ListRow(title: 'Refund · ${r['status']}', subtitle: _date(r['createdAt']), trailing: _naira.format((r['amountNaira'] as num?) ?? 0)))]]));

  Widget _payoutPage() => _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Payouts', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)), const SizedBox(height: 8), if (_payouts.isEmpty) const _Empty('Your financial partner will report payout timing and settlement records here.'), ..._payouts.map((p) => _ListRow(title: 'Payout · ${p['status']}', subtitle: _date(p['createdAt']), trailing: _naira.format((p['amountNaira'] as num?) ?? 0)))]));

  Widget _businessPage() => _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Business account', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)), const SizedBox(height: 10), _ListRow(title: _business, subtitle: widget.session['user']?['email']?.toString() ?? ''), _ListRow(title: 'Partner onboarding', subtitle: _partnerApproved ? 'Approved' : 'Awaiting financial partner review'), const _ListRow(title: 'Currency', subtitle: 'Nigerian naira (NGN)'), const SizedBox(height: 12), OutlinedButton(onPressed: widget.onSignOut, child: const Text('Sign out'))]));

  List<Widget> _paymentRows(List<Map<String, dynamic>> rows) => rows.isEmpty
      ? const [_Empty('Your payments will appear here.')]
      : rows.map((p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _ListRow(title: widget.demo ? 'Simulated payment' : (p['description']?.toString().isNotEmpty == true ? p['description'].toString() : 'Card payment'), subtitle: '${_date(p['createdAt'])} · ${p['status']}', trailing: _naira.format((p['amountNaira'] as num?) ?? 0)),
          if (!widget.demo && p['status'] == 'succeeded' && ['OWNER', 'MANAGER'].contains(widget.session['user']?['role'])) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _busy ? null : () => _refund(p), icon: const Icon(Icons.undo, size: 18), label: const Text('Request refund'))),
          const Divider(height: 1),
        ])).toList();

  String _date(dynamic value) { if (value == null) return 'Pending'; final parsed = DateTime.tryParse(value.toString()); return parsed == null ? 'Pending' : DateFormat.yMMMd('en_NG').add_jm().format(parsed.toLocal()); }
}

class _Brand extends StatelessWidget {
  const _Brand({this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max, children: [Container(width: 38, height: 38, decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(13)), alignment: Alignment.center, child: const Text('t', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 19))), const SizedBox(width: 10), const Text('TapDesk', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)), if (!compact) const Padding(padding: EdgeInsets.only(left: 7), child: Text('for business', style: TextStyle(color: Colors.black54)))]);
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(18), child: child));
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(color: Colors.black54, fontSize: 12)), const SizedBox(height: 5), Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: _green))]);
}

class _ListRow extends StatelessWidget {
  const _ListRow({required this.title, this.subtitle = '', this.trailing});
  final String title, subtitle;
  final String? trailing;
  @override
  Widget build(BuildContext context) => ListTile(contentPadding: EdgeInsets.zero, title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: subtitle.isEmpty ? null : Text(subtitle), trailing: trailing == null ? null : Text(trailing!, style: const TextStyle(fontWeight: FontWeight.w700)));
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 22), child: Center(child: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54))));
}

class _Notice extends StatelessWidget {
  const _Notice(this.message, {this.good = false});
  final String message;
  final bool good;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: good ? const Color(0xFFEAF5EC) : const Color(0xFFFFF3E2), borderRadius: BorderRadius.circular(14)), child: Text(message, style: TextStyle(color: good ? const Color(0xFF315B3E) : const Color(0xFF805415), fontSize: 13)));
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => _Notice(message);
}

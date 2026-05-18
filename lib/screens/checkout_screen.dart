import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/billing_info.dart';
import '../providers/auth_provider.dart';
import '../providers/cart_provider.dart';
import '../services/api_service.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _apiService = ApiService();

  // Form controllers
  final _addressCtrl = TextEditingController();
  final _apartmentCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  final _zipcodeCtrl = TextEditingController();

  bool _isLoadingBilling = true;
  bool _isSavingBilling = false;
  bool _isCheckingOut = false;
  bool _billingSaved = false;
  String? _errorMessage;

  /// Snapshot of cart items taken when the screen first opens.
  /// We intentionally do NOT update this from the live provider so that
  /// calling cart.clear() (after a successful order) does not wipe the
  /// order-summary UI before the success animation has taken over.
  late final List<dynamic> _snapshotItems;
  late double _snapshotTotal;

  late final AnimationController _successAnim;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    // Snapshot cart before anything can clear it.
    final cart = context.read<CartProvider>();
    _snapshotItems = cart.items.values.toList();
    _snapshotTotal = cart.total;
    _successAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _scaleAnim = CurvedAnimation(parent: _successAnim, curve: Curves.elasticOut);
    _loadBillingInfo();
  }

  @override
  void dispose() {
    _addressCtrl.dispose();
    _apartmentCtrl.dispose();
    _cityCtrl.dispose();
    _countryCtrl.dispose();
    _zipcodeCtrl.dispose();
    _successAnim.dispose();
    super.dispose();
  }

  Future<void> _loadBillingInfo() async {
    final token = context.read<AuthProvider>().token;
    if (token.isEmpty) {
      setState(() => _isLoadingBilling = false);
      return;
    }
    try {
      final data = await _apiService.getBillingInfo(token);
      if (data != null && mounted) {
        final billing = BillingInfo.fromJson(data);
        _addressCtrl.text = billing.address;
        _apartmentCtrl.text = billing.apartment;
        _cityCtrl.text = billing.city;
        _countryCtrl.text = billing.country;
        _zipcodeCtrl.text = billing.zipcode;
        if (!billing.isEmpty) setState(() => _billingSaved = true);
      }
    } catch (_) {
      // Silently ignore — user can still fill form manually
    } finally {
      if (mounted) setState(() => _isLoadingBilling = false);
    }
  }

  Future<void> _saveBillingInfo() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSavingBilling = true;
      _errorMessage = null;
    });

    final token = context.read<AuthProvider>().token;
    final billing = BillingInfo(
      address: _addressCtrl.text.trim(),
      apartment: _apartmentCtrl.text.trim(),
      city: _cityCtrl.text.trim(),
      country: _countryCtrl.text.trim(),
      zipcode: _zipcodeCtrl.text.trim(),
    );

    try {
      await _apiService.updateBillingInfo(token, billing.toJson());
      if (mounted) {
        setState(() {
          _isSavingBilling = false;
          _billingSaved = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.check_circle_outline, color: Colors.white),
                SizedBox(width: 12),
                Text('Billing address saved!'),
              ],
            ),
            backgroundColor: Colors.green.shade700,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } on ApiException catch (e) {
      setState(() {
        _isSavingBilling = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      setState(() {
        _isSavingBilling = false;
        _errorMessage = 'Network error. Please try again.';
      });
    }
  }

  Future<void> _placeOrder() async {
    if (!_billingSaved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please save your billing address first.'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }

    setState(() {
      _isCheckingOut = true;
      _errorMessage = null;
    });

    final token = context.read<AuthProvider>().token;

    try {
      // Sync local cart to server before checkout
      for (final item in _snapshotItems) {
        final productId = int.tryParse(item.product.id);
        if (productId != null) {
          try {
            await _apiService.addToCart(
              token,
              productId: productId,
              quantity: item.quantity,
            );
          } catch (_) {
            // Silently ignore individual add failures, as the item
            // might already be in the server cart
          }
        }
      }

      await _apiService.checkout(token);
      if (mounted) {
        context.read<CartProvider>().clear();
        setState(() => _isCheckingOut = false);
        _successAnim.forward();
        await Future.delayed(const Duration(milliseconds: 2800));
        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      }
    } on ApiException catch (e) {
      setState(() {
        _isCheckingOut = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      setState(() {
        _isCheckingOut = false;
        _errorMessage = 'Network error. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Only watch for changes that affect the button state (isEmpty check).
    // We deliberately use the snapshotted items for display so that
    // cart.clear() does not wipe the summary before the success animation fires.
    final cartProvider = context.watch<CartProvider>();
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Checkout'),
        centerTitle: true,
      ),
      body: AnimatedBuilder(
        animation: _successAnim,
        builder: (context, child) {
          if (_successAnim.value > 0) {
            return _buildSuccessView(colorScheme);
          }
          return child!;
        },
        child: _isLoadingBilling
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Order Summary ──────────────────────────────────────
                    _SectionHeader(
                      icon: Icons.receipt_long_outlined,
                      label: 'Order Summary',
                    ),
                    const SizedBox(height: 12),
                    _OrderSummaryCard(
                      cartProvider: cartProvider,
                      cartItems: _snapshotItems,
                    ),
                    const SizedBox(height: 28),

                    // ── Billing Details ────────────────────────────────────
                    _SectionHeader(
                      icon: Icons.location_on_outlined,
                      label: 'Billing Address',
                      trailing: _billingSaved
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.check_circle,
                                    size: 16, color: Colors.green.shade600),
                                const SizedBox(width: 4),
                                Text(
                                  'Saved',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.green.shade600,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),

                    if (_errorMessage != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline,
                                color: colorScheme.error, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(color: colorScheme.error),
                              ),
                            ),
                          ],
                        ),
                      ),

                    Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          _BillingField(
                            controller: _addressCtrl,
                            label: 'Street Address',
                            hint: '123 Main Street',
                            icon: Icons.home_outlined,
                            validator: (v) =>
                                v == null || v.trim().isEmpty ? 'Address is required' : null,
                          ),
                          const SizedBox(height: 16),
                          _BillingField(
                            controller: _apartmentCtrl,
                            label: 'Apartment / Suite (optional)',
                            hint: 'Apt 4B',
                            icon: Icons.apartment_outlined,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _BillingField(
                                  controller: _cityCtrl,
                                  label: 'City',
                                  hint: 'New York',
                                  icon: Icons.location_city_outlined,
                                  validator: (v) =>
                                      v == null || v.trim().isEmpty ? 'City required' : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _BillingField(
                                  controller: _zipcodeCtrl,
                                  label: 'ZIP / Postcode',
                                  hint: '10001',
                                  icon: Icons.markunread_mailbox_outlined,
                                  keyboardType: TextInputType.number,
                                  validator: (v) =>
                                      v == null || v.trim().isEmpty ? 'ZIP required' : null,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _BillingField(
                            controller: _countryCtrl,
                            label: 'Country',
                            hint: 'United States',
                            icon: Icons.flag_outlined,
                            validator: (v) =>
                                v == null || v.trim().isEmpty ? 'Country is required' : null,
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: OutlinedButton.icon(
                              onPressed: _isSavingBilling ? null : _saveBillingInfo,
                              icon: _isSavingBilling
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.save_outlined),
                              label: Text(
                                _isSavingBilling ? 'Saving...' : 'Save Billing Address',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),

      // ── Sticky Checkout Bottom Bar ─────────────────────────────────────────
      bottomNavigationBar: _successAnim.value > 0
          ? null
          : ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  decoration: BoxDecoration(
                    color: colorScheme.surface.withValues(alpha: 0.85),
                    border: Border(
                      top: BorderSide(
                          color: colorScheme.outlineVariant, width: 0.5),
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Total',
                                style: Theme.of(context).textTheme.titleMedium),
                            Text(
                              '\$${_snapshotTotal.toStringAsFixed(2)}',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.primary,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: FilledButton.icon(
                            onPressed:
                                (_isCheckingOut || _snapshotItems.isEmpty) ? null : _placeOrder,
                            icon: _isCheckingOut
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                        color: Colors.white, strokeWidth: 2.5),
                                  )
                                : const Icon(Icons.shopping_bag_outlined),
                            label: Text(
                              _isCheckingOut ? 'Placing Order...' : 'Place Order',
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildSuccessView(ColorScheme colorScheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ScaleTransition(
              scale: _scaleAnim,
              child: Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      colorScheme.primary.withValues(alpha: 0.15),
                      colorScheme.primary.withValues(alpha: 0.05),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 80,
                  color: colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 28),
            Text(
              'Order Placed!',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            Text(
              'Thank you for your purchase.\nYour order has been received and is being processed.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 15,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 12),
            Text(
              'Returning to home...',
              style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Reusable Section Header ────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget? trailing;

  const _SectionHeader({
    required this.icon,
    required this.label,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          label,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const Spacer(),
        if (trailing != null) trailing!,
      ],
    );
  }
}

// ─── Order Summary Card ──────────────────────────────────────────────────────

class _OrderSummaryCard extends StatelessWidget {
  final CartProvider cartProvider;
  final List<dynamic> cartItems;

  const _OrderSummaryCard({
    required this.cartProvider,
    required this.cartItems,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          ...cartItems.map((item) => Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.product.name,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('x${item.quantity}',
                        style: TextStyle(color: colorScheme.onSurfaceVariant)),
                    const SizedBox(width: 16),
                    Text(
                      '\$${item.totalPrice.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              )),
          Divider(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              height: 1),
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              children: [
                _SummaryRow(
                    label: 'Subtotal',
                    value: '\$${cartProvider.subtotal.toStringAsFixed(2)}'),
                const SizedBox(height: 6),
                _SummaryRow(
                    label: 'Tax (8%)',
                    value: '\$${cartProvider.tax.toStringAsFixed(2)}',
                    isSecondary: true),
                const SizedBox(height: 10),
                _SummaryRow(
                  label: 'Total',
                  value: '\$${cartProvider.total.toStringAsFixed(2)}',
                  isBold: true,
                  color: colorScheme.primary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isBold;
  final bool isSecondary;
  final Color? color;

  const _SummaryRow({
    required this.label,
    required this.value,
    this.isBold = false,
    this.isSecondary = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textColor = isSecondary ? colorScheme.onSurfaceVariant : null;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            color: color ?? textColor,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            fontSize: isBold ? 17 : null,
            color: color ?? textColor,
          ),
        ),
      ],
    );
  }
}

// ─── Billing Form Field ──────────────────────────────────────────────────────

class _BillingField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final String? Function(String?)? validator;
  final TextInputType keyboardType;

  const _BillingField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.validator,
    this.keyboardType = TextInputType.text,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
              color: Theme.of(context)
                  .colorScheme
                  .outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
              color: Theme.of(context).colorScheme.primary, width: 2),
        ),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }
}

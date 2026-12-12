import 'package:flutter/material.dart';

import '../../core/constants/countries.dart';
import '../../core/theme/app_fonts.dart';
import '../../core/theme/payment_colors.dart';

/// Customer contact phone input shared by the service-booking and
/// product-order checkout flows.
///
/// The number entered here is the number BMee, the service provider, or the
/// delivery team may use to reach the customer. It is persisted on the
/// transaction and is independent of the Mobile Money payment number.
class CustomerContactPhoneField extends StatelessWidget {
  const CustomerContactPhoneField({
    super.key,
    required this.controller,
    required this.countryCode,
    required this.onChanged,
    this.errorText,
  });

  final TextEditingController controller;
  final String countryCode;
  final VoidCallback onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PaymentColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PaymentColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Contact details',
            style: AppFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: PaymentColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            "We'll use this number to contact you about your booking or order.",
            style: AppFonts.poppins(
              fontSize: 13,
              color: PaymentColors.mutedText,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Phone number we can reach you at *',
            style: AppFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: PaymentColors.text,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('contact_phone'),
            controller: controller,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              hintText:
                  '${countryByCode(countryCode)?.dialingCode ?? '+250'} XXX XXX XXX',
              errorText: errorText,
              filled: true,
              fillColor: PaymentColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: PaymentColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: PaymentColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: PaymentColors.primary,
                  width: 1.5,
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
            ),
            style: AppFonts.poppins(fontSize: 15),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: PaymentColors.mutedText,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'BMee, your service provider, or the delivery team may call '
                  'you on this number about this booking or order.',
                  style: AppFonts.poppins(
                    fontSize: 12,
                    color: PaymentColors.mutedText,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Asks whether the Mobile Money payment number matches the contact phone.
///
/// When [sameAsContact] is true the payment number is derived from the contact
/// phone and no second input is shown. When false, a separate payment number
/// is requested through [MobileMoneyPaymentPhoneField].
class MobileMoneySameNumberQuestion extends StatelessWidget {
  const MobileMoneySameNumberQuestion({
    super.key,
    required this.sameAsContact,
    required this.onChanged,
  });

  final bool sameAsContact;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PaymentColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PaymentColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Is your Mobile Money payment number the same as your contact phone number?',
            style: AppFonts.poppins(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: PaymentColors.text,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          _SameNumberOption(
            optionKey: const Key('mm_same_number_yes'),
            label: 'Yes, use the same number',
            selected: sameAsContact,
            onTap: () => onChanged(true),
          ),
          const SizedBox(height: 8),
          _SameNumberOption(
            optionKey: const Key('mm_same_number_no'),
            label: 'No, use a different number',
            selected: !sameAsContact,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _SameNumberOption extends StatelessWidget {
  const _SameNumberOption({
    required this.optionKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key optionKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: optionKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? PaymentColors.infoBackground
              : PaymentColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? PaymentColors.primary : PaymentColors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: selected
                  ? PaymentColors.primary
                  : PaymentColors.mutedText,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: AppFonts.poppins(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? PaymentColors.text : PaymentColors.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Separate Mobile Money payment number input, shown when the customer chooses
/// a different payment number from their contact phone.
class MobileMoneyPaymentPhoneField extends StatelessWidget {
  const MobileMoneyPaymentPhoneField({
    super.key,
    required this.controller,
    required this.countryCode,
    required this.onChanged,
    this.errorText,
  });

  final TextEditingController controller;
  final String countryCode;
  final VoidCallback onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PaymentColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PaymentColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Mobile Money number to pay with',
            style: AppFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: PaymentColors.text,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('mobile_money_payment_phone'),
            controller: controller,
            keyboardType: TextInputType.phone,
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              hintText:
                  '${countryByCode(countryCode)?.dialingCode ?? '+250'} XXX XXX XXX',
              errorText: errorText,
              filled: true,
              fillColor: PaymentColors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: PaymentColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: PaymentColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: PaymentColors.primary,
                  width: 1.5,
                ),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
            ),
            style: AppFonts.poppins(fontSize: 15),
          ),
          const SizedBox(height: 8),
          Text(
            'A payment request will be sent to this number.',
            style: AppFonts.poppins(
              fontSize: 12,
              color: PaymentColors.mutedText,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

/// Read-only summary of the number the Mobile Money payment will use.
class MobileMoneyPaymentNumberSummary extends StatelessWidget {
  const MobileMoneyPaymentNumberSummary({
    super.key,
    required this.paymentPhone,
    required this.sameAsContact,
  });

  final String paymentPhone;
  final bool sameAsContact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: PaymentColors.infoBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PaymentColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.phone_iphone_rounded,
            size: 18,
            color: PaymentColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Payment will be requested on',
                  style: AppFonts.poppins(
                    fontSize: 12,
                    color: PaymentColors.mutedText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  paymentPhone,
                  key: const Key('mm_payment_number_summary'),
                  style: AppFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: PaymentColors.primaryDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sameAsContact
                      ? 'Same as your contact phone number.'
                      : 'Different from your contact phone number.',
                  style: AppFonts.poppins(
                    fontSize: 12,
                    color: PaymentColors.mutedText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

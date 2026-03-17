import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';

import '../../../../core/services/pending_phone_notifier.dart';
import '../../../profile/presentation/providers/profile_provider.dart';

// ─── Page ─────────────────────────────────────────────────────────────────────

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _pageController = PageController();
  int _currentStep = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = <Widget>[
      _PhoneStep(
        onContinue: _handleContinue,
        onSkip: _handleSkip,
      ),
      // Future steps: add here
    ];

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF071A0E),
              Color(0xFF0A1628),
              Color(0xFF0D0D1A),
            ],
            stops: [0.0, 0.5, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: steps,
                ),
              ),
              if (steps.length > 1) ...[
                SmoothPageIndicator(
                  controller: _pageController,
                  count: steps.length,
                  effect: const WormEffect(
                    activeDotColor: Color(0xFF4CAF50),
                    dotColor: Colors.white24,
                    dotHeight: 8,
                    dotWidth: 8,
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // Returns true if the phone was saved successfully.
  Future<bool> _handleContinue(String rawDigits) async {
    final updated = await ref
        .read(profileNotifierProvider.notifier)
        .setPhone(rawDigits);

    if (updated == null) return false; // error handled by the step widget

    await ref.read(pendingPhoneNotifierProvider).clearPending();
    if (mounted) context.go('/');
    return true;
  }

  Future<void> _handleSkip() async {
    await ref.read(pendingPhoneNotifierProvider).clearPending();
    if (mounted) context.go('/');
  }
}

// ─── Phone step ───────────────────────────────────────────────────────────────

class _PhoneStep extends ConsumerStatefulWidget {
  final Future<bool> Function(String rawDigits) onContinue;
  final Future<void> Function() onSkip;

  const _PhoneStep({required this.onContinue, required this.onSkip});

  @override
  ConsumerState<_PhoneStep> createState() => _PhoneStepState();
}

class _PhoneStepState extends ConsumerState<_PhoneStep> {
  final _phoneController = TextEditingController();
  final _phoneMask = MaskTextInputFormatter(
    mask: '(##) #####-####',
    filter: {'#': RegExp(r'[0-9]')},
  );
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final pending = ref.read(pendingPhoneNotifierProvider).pendingPhone;
    if (pending != null) {
      _phoneController.text = _applyMask(pending);
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  // Converts raw digits "11912345678" → "(11) 91234-5678" for pre-fill.
  String _applyMask(String digits) {
    if (digits.length == 11) {
      return '(${digits.substring(0, 2)}) '
          '${digits.substring(2, 7)}-'
          '${digits.substring(7)}';
    }
    return digits;
  }

  Future<void> _continue() async {
    final rawDigits = _phoneMask.getUnmaskedText();

    if (_phoneController.text.trim().isEmpty) {
      setState(() => _error = 'Informe seu número de telefone.');
      return;
    }
    if (rawDigits.length < 11) {
      setState(() => _error = 'Número de telefone incompleto.');
      return;
    }

    setState(() { _loading = true; _error = null; });
    final success = await widget.onContinue(rawDigits);
    if (mounted && !success) {
      setState(() {
        _loading = false;
        _error = 'Erro ao salvar. Tente novamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Icon
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF25D366).withOpacity(0.15),
                border: Border.all(
                  color: const Color(0xFF25D366).withOpacity(0.4),
                  width: 2,
                ),
              ),
              child: const Icon(
                Icons.chat_rounded,
                size: 42,
                color: Color(0xFF25D366),
              ),
            ),
          ),
          const SizedBox(height: 28),

          // Title
          const Text(
            'Conecte seu WhatsApp',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 12),

          // Subtitle
          Text(
            'Seu número será usado pelo assistente financeiro Moneta no WhatsApp. Você receberá insights e poderá registrar gastos por lá.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Colors.white.withOpacity(0.55),
              height: 1.6,
            ),
          ),
          const SizedBox(height: 36),

          // Phone field
          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            inputFormatters: [_phoneMask],
            style: const TextStyle(color: Colors.white, fontSize: 16),
            decoration: InputDecoration(
              labelText: 'Telefone (WhatsApp)',
              labelStyle:
                  TextStyle(color: Colors.white.withOpacity(0.45), fontSize: 14),
              prefixIcon: const Icon(Icons.phone_outlined,
                  color: Colors.white38, size: 20),
              filled: true,
              fillColor: Colors.white.withOpacity(0.07),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    BorderSide(color: Colors.white.withOpacity(0.12)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    BorderSide(color: Colors.white.withOpacity(0.12)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    const BorderSide(color: Color(0xFF4CAF50), width: 2),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
            ),
          ),

          // Error banner
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: const Color(0xFFFF4444).withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: const Color(0xFFFF4444).withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: Color(0xFFFF4444), size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                          color: Color(0xFFFF4444),
                          fontSize: 13,
                          fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),

          // Continue button
          GestureDetector(
            onTap: _loading ? null : _continue,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 52,
              decoration: BoxDecoration(
                gradient: _loading
                    ? null
                    : const LinearGradient(
                        colors: [Color(0xFF43A047), Color(0xFF1B5E20)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                color: _loading ? Colors.white12 : null,
                borderRadius: BorderRadius.circular(14),
                boxShadow: _loading
                    ? []
                    : [
                        BoxShadow(
                          color: const Color(0xFF4CAF50).withOpacity(0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
              ),
              child: Center(
                child: _loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5),
                      )
                    : const Text(
                        'Continuar',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Skip link
          GestureDetector(
            onTap: _loading ? null : widget.onSkip,
            child: Center(
              child: Text(
                'Pular por agora',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.4),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

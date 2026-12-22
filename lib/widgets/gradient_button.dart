import 'package:material_ui/material_ui.dart';

import 'studio_button.dart';

/// Compatibility wrapper delegating to [StudioButton].
///
/// The previous infinite holographic sheen sweep was removed to keep idle GPU
/// usage at zero and match the restrained "Diapason" identity.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.loading = false,
    this.height = 50,
    this.expand = true,
    this.danger = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool loading;
  final double height;
  final bool expand;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return StudioButton(
      onPressed: onPressed,
      label: label,
      icon: icon,
      loading: loading,
      height: height,
      expand: expand,
      variant: danger
          ? StudioButtonVariant.danger
          : StudioButtonVariant.primary,
    );
  }
}

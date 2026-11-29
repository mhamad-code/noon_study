import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class NoonColors {
  final bool dark;
  const NoonColors(this.dark);

  static NoonColors of(BuildContext context) =>
      NoonColors(Theme.of(context).brightness == Brightness.dark);

  Color get bg1 => dark ? const Color(0xFF1B1230) : const Color(0xFFFFF8EC);
  Color get bg2 => dark ? const Color(0xFF221533) : const Color(0xFFF1E9FF);
  Color get text => dark ? Colors.white : const Color(0xFF2A1B45);
  Color get muted => text.withOpacity(0.62);
  Color get fill =>
      dark ? Colors.white.withOpacity(0.08) : Colors.white.withOpacity(0.72);
  Color get border => dark
      ? Colors.white.withOpacity(0.18)
      : const Color(0xFF2A1B45).withOpacity(0.10);
  Color get gold => dark ? const Color(0xFFFFB23E) : const Color(0xFFD97F00);
  Color get purple =>
      dark ? const Color(0xFFB892FF) : const Color(0xFF7C4DFF);
  Color get teal => dark ? const Color(0xFF5EEAD4) : const Color(0xFF0E9F8E);
  Color get onAccent => const Color(0xFF1B1230);
}

ThemeData buildTheme(bool dark) {
  final c = NoonColors(dark);
  final base =
      ThemeData(brightness: dark ? Brightness.dark : Brightness.light);
  return base.copyWith(
    scaffoldBackgroundColor: c.bg1,
    colorScheme: base.colorScheme
        .copyWith(primary: c.gold, secondary: c.purple, tertiary: c.teal),
    textTheme: base.textTheme.apply(bodyColor: c.text, displayColor: c.text),
  );
}

class Glass extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: c.fill,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: c.border),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  final double? top, left, right, bottom;
  final double size;
  final Color color;
  final double opacity;
  const _Glow({
    this.top,
    this.left,
    this.right,
    this.bottom,
    required this.size,
    required this.color,
    required this.opacity,
  });

  @override
  Widget build(BuildContext context) => Positioned(
        top: top,
        left: left,
        right: right,
        bottom: bottom,
        child: IgnorePointer(
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [color.withOpacity(opacity), color.withOpacity(0)],
              ),
            ),
          ),
        ),
      );
}

class NoonBackground extends StatelessWidget {
  final Widget child;
  const NoonBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = NoonColors.of(context);
    final a = c.dark ? 0.35 : 0.22;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: c.dark ? Brightness.light : Brightness.dark,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [c.bg1, c.bg2],
              ),
            ),
          ),
          _Glow(top: -80, right: -60, size: 260, color: c.gold, opacity: a),
          _Glow(top: 300, left: -120, size: 300, color: c.purple, opacity: a),
          _Glow(bottom: -100, right: -40, size: 240, color: c.teal, opacity: a),
          child,
        ],
      ),
    );
  }
}

class IconBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool busy;
  const IconBtn({
    super.key,
    required this.icon,
    required this.color,
    required this.onTap,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Glass(
          radius: 20,
          padding: const EdgeInsets.all(12),
          child: busy
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: color),
                )
              : Icon(icon, color: color),
        ),
      );
}

class ActionBtn extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;
  final Future<void> Function() onTap;
  const ActionBtn({
    super.key,
    required this.text,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: GestureDetector(
          onTap: () => onTap(),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: color.withOpacity(0.16),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      );
}

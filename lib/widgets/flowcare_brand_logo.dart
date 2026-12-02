import 'package:flutter/material.dart';

/// FlowCare brand badge matching Web's `.fc-logo` (`#2563EB -> #06B6D4` with bold white "F").
class FlowCareBrandLogo extends StatelessWidget {
  final double size;
  final double? borderRadius;

  const FlowCareBrandLogo({
    super.key,
    this.size = 34,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? (size * 0.22);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2563EB), Color(0xFF06B6D4)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        'F',
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.56,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    );
  }
}

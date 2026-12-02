import 'package:flutter/material.dart';

class CustomElevatedButton extends StatelessWidget {
  final void Function()? onPressed;
  final Widget? child;
  final String? text;
  final Color? backGroundColor;

  const CustomElevatedButton({
    super.key,
    required this.onPressed,
    this.child,
    this.text,
    this.backGroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          backgroundColor: backGroundColor,
        ),
        child:
            child ??
            Text(
              text ?? '',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
      ),
    );
  }
}

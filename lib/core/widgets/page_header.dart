import 'package:flutter/material.dart';

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.trailing, this.badge});

  final String title;
  final Widget? trailing;

  /// Метка сразу после заголовка, например «Бета».
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              if (badge case final badge?) ...[
                const SizedBox(width: 12),
                badge,
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

EdgeInsets pagePadding({double top = 24, double bottom = 32}) =>
    EdgeInsets.fromLTRB(28, top, 28, bottom);

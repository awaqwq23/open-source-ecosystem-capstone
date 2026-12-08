import 'package:flutter/material.dart';

/// X 风格的等宽标签栏：文字 + 选中下划线，窄屏横向滚动。
class AppUnderlineTabBar extends StatelessWidget {
  const AppUnderlineTabBar({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.minItemWidth = 88,
    this.maxItemWidth = 168,
    this.height = 48,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final double minItemWidth;
  final double maxItemWidth;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth / labels.length;
          final itemWidth = width.clamp(minItemWidth, maxItemWidth);
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  SizedBox(
                    width: itemWidth,
                    child: _TabItem(
                      label: labels[i],
                      selected: i == index,
                      height: height,
                      onTap: () => onChanged(i),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.label,
    required this.selected,
    required this.height,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? colors.onSurface : colors.onSurfaceVariant,
              ),
            ),
            Positioned(
              bottom: 0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                height: 2.5,
                width: selected ? 44 : 0,
                decoration: BoxDecoration(
                  color: colors.onSurface,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

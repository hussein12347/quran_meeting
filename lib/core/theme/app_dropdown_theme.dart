import 'package:animated_custom_dropdown/custom_dropdown.dart';
import 'package:flutter/material.dart';

class AppDropdownTheme {
  /// المظهر العام للدروب داون (الحاوية، الحواف، الألوان)
  static CustomDropdownDecoration getDecoration(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;

    return CustomDropdownDecoration(
      // --- الألوان والخلفيات ---
      // في حالة الإغلاق: لون هادئ يندمج مع الخلفية
      closedFillColor: isDark
          ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
          : colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
      // في حالة الفتح: لون واضح لإبراز القائمة
      expandedFillColor: isDark
          ? colorScheme.surfaceContainerHigh
          : theme.cardColor,

      // --- الحواف (Borders) ---
      closedBorderRadius: BorderRadius.circular(14),
      expandedBorderRadius: BorderRadius.circular(14),
      closedBorder: Border.all(
        color: isDark
            ? colorScheme.outlineVariant.withValues(alpha: 0.2)
            : colorScheme.outlineVariant,
        width: 1.2,
      ),
      expandedBorder: Border.all(
        color: colorScheme.primary.withValues(alpha: 0.6),
        width: 1.5,
      ),

      // --- النصوص (Typography) ---
      hintStyle: theme.textTheme.bodyMedium?.copyWith(
        color: theme.hintColor.withValues(alpha: 0.6),
      ),
      headerStyle: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: colorScheme.onSurface,
      ),
      noResultFoundStyle: theme.textTheme.bodyMedium?.copyWith(
        color: colorScheme.error,
      ),

      // --- ثيم مربع البحث ---
      searchFieldDecoration: SearchFieldDecoration(
        fillColor: isDark
            ? colorScheme.surface
            : colorScheme.surfaceContainerLow,
        prefixIcon: Icon(
          Icons.search_rounded,
          color: colorScheme.primary,
          size: 22,
        ),
        constraints: const BoxConstraints(maxHeight: 48),
        textStyle: theme.textTheme.bodyMedium,
        hintStyle: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: colorScheme.primary.withValues(alpha: 0.5),
          ),
        ),
      ),

      // --- تفاعل القائمة (List Item) ---
      listItemDecoration: ListItemDecoration(
        selectedColor: colorScheme.primary.withValues(alpha: 0.1),
        highlightColor: colorScheme.primary.withValues(alpha: 0.05),
      ),
    );
  }

  /// تصميم كبسولات الاختيار المتعدد (Multi-select Chips)
  static Widget buildCustomChip({
    required BuildContext context,
    required String label,
    required VoidCallback onDeleted,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onDeleted,
            child: Icon(
              Icons.close_rounded,
              size: 14,
              color: colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  /// تصميم شكل العنصر داخل القائمة المفتوحة
  static Widget buildListItem(
    BuildContext context,
    String label,
    bool isSelected,
  ) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: isSelected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        if (isSelected)
          Icon(
            Icons.check_circle_rounded,
            size: 18,
            color: theme.colorScheme.primary,
          ),
      ],
    );
  }
}

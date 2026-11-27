import 'package:flutter/material.dart';

class AppThemes {
  // ============================ الثيمات الفاتحة الكاملة (Light) ============================

  // ألوان أحمر ووردي
  static ThemeData get lightRed => _createLightTheme(
    name: 'أحمر',
    primary: const Color(0xFFD32F2F),
    secondary: const Color(0xFFEF5350),
    primaryVariant: const Color(0xFFB71C1C),
    surface: Colors.white,
    background: const Color(0xFFFEF7F7),
    onBackground: const Color(0xFF311313),
  );

  static ThemeData get lightPink => _createLightTheme(
    name: 'وردي',
    primary: const Color(0xFFC2185B),
    secondary: const Color(0xFFEC407A),
    primaryVariant: const Color(0xFF880E4F),
    surface: Colors.white,
    background: const Color(0xFFFEF7F9),
    onBackground: const Color(0xFF31131E),
  );

  static ThemeData get lightPurple => _createLightTheme(
    name: 'بنفسجي',
    primary: const Color(0xFF6A1B9A),
    secondary: const Color(0xFF9C27B0),
    primaryVariant: const Color(0xFF4A148C),
    surface: Colors.white,
    background: const Color(0xFFF9F5FD),
    onBackground: const Color(0xFF2D1B3D),
  );

  static ThemeData get lightDeepPurple => _createLightTheme(
    name: 'بنفسجي عميق',
    primary: const Color(0xFF4527A0),
    secondary: const Color(0xFF673AB7),
    primaryVariant: const Color(0xFF311B92),
    surface: Colors.white,
    background: const Color(0xFFF7F5FD),
    onBackground: const Color(0xFF221842),
  );

  static ThemeData get lightIndigo => _createLightTheme(
    name: 'نيلي',
    primary: const Color(0xFF283593),
    secondary: const Color(0xFF3F51B5),
    primaryVariant: const Color(0xFF1A237E),
    surface: Colors.white,
    background: const Color(0xFFF5F6FD),
    onBackground: const Color(0xFF1C1F33),
  );

  static ThemeData get lightBlue => _createLightTheme(
    name: 'أزرق',
    primary: const Color(0xFF1565C0),
    secondary: const Color(0xFF2196F3),
    primaryVariant: const Color(0xFF0D47A1),
    surface: Colors.white,
    background: const Color(0xFFF5F7FA),
    onBackground: const Color(0xFF18273C),
  );

  static ThemeData get lightLightBlue => _createLightTheme(
    name: 'أزرق فاتح',
    primary: const Color(0xFF0277BD),
    secondary: const Color(0xFF03A9F4),
    primaryVariant: const Color(0xFF01579B),
    surface: Colors.white,
    background: const Color(0xFFF5FAFD),
    onBackground: const Color(0xFF152A37),
  );

  static ThemeData get lightCyan => _createLightTheme(
    name: 'سماوي',
    primary: const Color(0xFF00838F),
    secondary: const Color(0xFF00BCD4),
    primaryVariant: const Color(0xFF006064),
    surface: Colors.white,
    background: const Color(0xFFF5FDFE),
    onBackground: const Color(0xFF152D30),
  );

  static ThemeData get lightTeal => _createLightTheme(
    name: 'تركواز',
    primary: const Color(0xFF00695C),
    secondary: const Color(0xFF009688),
    primaryVariant: const Color(0xFF004D40),
    surface: Colors.white,
    background: const Color(0xFFF5F9F8),
    onBackground: const Color(0xFF152C29),
  );

  static ThemeData get lightGreen => _createLightTheme(
    name: 'أخضر',
    primary: const Color(0xFF2E7D32),
    secondary: const Color(0xFF4CAF50),
    primaryVariant: const Color(0xFF1B5E20),
    surface: Colors.white,
    background: const Color(0xFFF5F9F5),
    onBackground: const Color(0xFF1C2A1D),
  );

  static ThemeData get lightLightGreen => _createLightTheme(
    name: 'أخضر فاتح',
    primary: const Color(0xFF558B2F),
    secondary: const Color(0xFF7CB342),
    primaryVariant: const Color(0xFF33691E),
    surface: Colors.white,
    background: const Color(0xFFF8F9F5),
    onBackground: const Color(0xFF232D1B),
  );

  static ThemeData get lightLime => _createLightTheme(
    name: 'ليموني',
    primary: const Color(0xFF9E9D24),
    secondary: const Color(0xFFCDDC39),
    primaryVariant: const Color(0xFF827717),
    surface: Colors.white,
    background: const Color(0xFFFBFBF5),
    onBackground: const Color(0xFF2E2E1E),
    onPrimary: Colors.black, // نص أسود على خلفية صفراء
  );

  static ThemeData get lightYellow => _createLightTheme(
    name: 'أصفر',
    primary: const Color(0xFFF9A825),
    secondary: const Color(0xFFFFEB3B),
    primaryVariant: const Color(0xFFF57F17),
    surface: Colors.white,
    background: const Color(0xFFFEFDF5),
    onBackground: const Color(0xFF332B14),
    onPrimary: Colors.black, // نص أسود على خلفية صفراء
  );

  static ThemeData get lightAmber => _createLightTheme(
    name: 'كهرماني',
    primary: const Color(0xFFFF8F00),
    secondary: const Color(0xFFFFC107),
    primaryVariant: const Color(0xFFFF6F00),
    surface: Colors.white,
    background: const Color(0xFFFEFAF5),
    onBackground: const Color(0xFF332715),
    onPrimary: Colors.black, // نص أسود على خلفية برتقالية
  );

  static ThemeData get lightOrange => _createLightTheme(
    name: 'برتقالي',
    primary: const Color(0xFFEF6C00),
    secondary: const Color(0xFFFF9800),
    primaryVariant: const Color(0xFFE65100),
    surface: Colors.white,
    background: const Color(0xFFFEF8F3),
    onBackground: const Color(0xFF312215),
    onPrimary: Colors.white, // نص أبيض على خلفية برتقالية داكنة
  );

  static ThemeData get lightDeepOrange => _createLightTheme(
    name: 'برتقالي عميق',
    primary: const Color(0xFFD84315),
    secondary: const Color(0xFFFF5722),
    primaryVariant: const Color(0xFFBF360C),
    surface: Colors.white,
    background: const Color(0xFFFEF6F3),
    onBackground: const Color(0xFF2E1C15),
    onPrimary: Colors.white, // نص أبيض على خلفية برتقالية داكنة
  );

  static ThemeData get lightBrown => _createLightTheme(
    name: 'بني',
    primary: const Color(0xFF5D4037),
    secondary: const Color(0xFF795548),
    primaryVariant: const Color(0xFF3E2723),
    surface: Colors.white,
    background: const Color(0xFFF9F7F6),
    onBackground: const Color(0xFF241C1A),
    onPrimary: Colors.white, // نص أبيض على خلفية بنية
  );

  static ThemeData get lightGrey => _createLightTheme(
    name: 'رمادي',
    primary: const Color(0xFF616161),
    secondary: const Color(0xFF9E9E9E),
    primaryVariant: const Color(0xFF424242),
    surface: Colors.white,
    background: const Color(0xFFFAFAFA),
    onBackground: const Color(0xFF212121),
    onPrimary: Colors.white, // نص أبيض على خلفية رمادية داكنة
  );

  static ThemeData get lightBlueGrey => _createLightTheme(
    name: 'أزرق رمادي',
    primary: const Color(0xFF37474F),
    secondary: const Color(0xFF607D8B),
    primaryVariant: const Color(0xFF263238),
    surface: Colors.white,
    background: const Color(0xFFF7F9FA),
    onBackground: const Color(0xFF1A2327),
    onPrimary: Colors.white, // نص أبيض على خلفية زرقاء رمادية
  );

  // ============================ الثيمات الداكنة الكاملة (Dark) ============================

  static ThemeData get darkRed => _createDarkTheme(
    name: 'أحمر داكن',
    primary: const Color(0xFFEF9A9A),
    secondary: const Color(0xFFE57373),
    primaryVariant: const Color(0xFFD32F2F),
    surface: const Color(0xFF1A1212),
    background: const Color(0xFF120C0C),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أحمر فاتح
    onSecondary: Colors.black, // نص أسود على أحمر فاتح
  );

  static ThemeData get darkPink => _createDarkTheme(
    name: 'وردي داكن',
    primary: const Color(0xFFF48FB1),
    secondary: const Color(0xFFF06292),
    primaryVariant: const Color(0xFFC2185B),
    surface: const Color(0xFF1A1215),
    background: const Color(0xFF120C0F),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على وردي فاتح
    onSecondary: Colors.black, // نص أسود على وردي فاتح
  );

  static ThemeData get darkPurple => _createDarkTheme(
    name: 'بنفسجي داكن',
    primary: const Color(0xFFCE93D8),
    secondary: const Color(0xFFBA68C8),
    primaryVariant: const Color(0xFF6A1B9A),
    surface: const Color(0xFF1A121D),
    background: const Color(0xFF120C17),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على بنفسجي فاتح
    onSecondary: Colors.black, // نص أسود على بنفسجي فاتح
  );

  static ThemeData get darkDeepPurple => _createDarkTheme(
    name: 'بنفسجي عميق داكن',
    primary: const Color(0xFFB39DDB),
    secondary: const Color(0xFF9575CD),
    primaryVariant: const Color(0xFF4527A0),
    surface: const Color(0xFF14121D),
    background: const Color(0xFF0E0C17),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على بنفسجي فاتح
    onSecondary: Colors.black, // نص أسود على بنفسجي فاتح
  );

  static ThemeData get darkIndigo => _createDarkTheme(
    name: 'نيلي داكن',
    primary: const Color(0xFF9FA8DA),
    secondary: const Color(0xFF7986CB),
    primaryVariant: const Color(0xFF283593),
    surface: const Color(0xFF12131D),
    background: const Color(0xFF0C0D17),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على نيلي فاتح
    onSecondary: Colors.black, // نص أسود على نيلي فاتح
  );

  static ThemeData get darkBlue => _createDarkTheme(
    name: 'أزرق داكن',
    primary: const Color(0xFF90CAF9),
    secondary: const Color(0xFF64B5F6),
    primaryVariant: const Color(0xFF1565C0),
    surface: const Color(0xFF121826),
    background: const Color(0xFF0A0E17),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أزرق فاتح
    onSecondary: Colors.black, // نص أسود على أزرق فاتح
  );

  static ThemeData get darkLightBlue => _createDarkTheme(
    name: 'أزرق فاتح داكن',
    primary: const Color(0xFF81D4FA),
    secondary: const Color(0xFF4FC3F7),
    primaryVariant: const Color(0xFF0277BD),
    surface: const Color(0xFF0F1A26),
    background: const Color(0xFF09121A),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أزرق فاتح
    onSecondary: Colors.black, // نص أسود على أزرق فاتح
  );

  static ThemeData get darkCyan => _createDarkTheme(
    name: 'سماوي داكن',
    primary: const Color(0xFF80DEEA),
    secondary: const Color(0xFF4DD0E1),
    primaryVariant: const Color(0xFF00838F),
    surface: const Color(0xFF0D1A26),
    background: const Color(0xFF08111A),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على سماوي فاتح
    onSecondary: Colors.black, // نص أسود على سماوي فاتح
  );

  static ThemeData get darkTeal => _createDarkTheme(
    name: 'تركواز داكن',
    primary: const Color(0xFF80CBC4),
    secondary: const Color(0xFF4DB6AC),
    primaryVariant: const Color(0xFF00695C),
    surface: const Color(0xFF0D1A18),
    background: const Color(0xFF081110),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على تركواز فاتح
    onSecondary: Colors.black, // نص أسود على تركواز فاتح
  );

  static ThemeData get darkGreen => _createDarkTheme(
    name: 'أخضر داكن',
    primary: const Color(0xFFA5D6A7),
    secondary: const Color(0xFF81C784),
    primaryVariant: const Color(0xFF2E7D32),
    surface: const Color(0xFF0D1A0D),
    background: const Color(0xFF081008),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أخضر فاتح
    onSecondary: Colors.black, // نص أسود على أخضر فاتح
  );

  static ThemeData get darkLightGreen => _createDarkTheme(
    name: 'أخضر فاتح داكن',
    primary: const Color(0xFFC5E1A5),
    secondary: const Color(0xFFAED581),
    primaryVariant: const Color(0xFF558B2F),
    surface: const Color(0xFF111A0D),
    background: const Color(0xFF0B1208),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أخضر فاتح
    onSecondary: Colors.black, // نص أسود على أخضر فاتح
  );

  static ThemeData get darkLime => _createDarkTheme(
    name: 'ليموني داكن',
    primary: const Color(0xFFE6EE9C),
    secondary: const Color(0xFFDCE775),
    primaryVariant: const Color(0xFF9E9D24),
    surface: const Color(0xFF1A1A0D),
    background: const Color(0xFF121208),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على ليموني فاتح
    onSecondary: Colors.black, // نص أسود على ليموني فاتح
  );

  static ThemeData get darkYellow => _createDarkTheme(
    name: 'أصفر داكن',
    primary: const Color(0xFFFFF59D),
    secondary: const Color(0xFFFFF176),
    primaryVariant: const Color(0xFFF9A825),
    surface: const Color(0xFF1A180D),
    background: const Color(0xFF121008),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أصفر فاتح
    onSecondary: Colors.black, // نص أسود على أصفر فاتح
  );

  static ThemeData get darkAmber => _createDarkTheme(
    name: 'كهرماني داكن',
    primary: const Color(0xFFFFE082),
    secondary: const Color(0xFFFFD54F),
    primaryVariant: const Color(0xFFFF8F00),
    surface: const Color(0xFF1A160D),
    background: const Color(0xFF120E08),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على كهرماني فاتح
    onSecondary: Colors.black, // نص أسود على كهرماني فاتح
  );

  static ThemeData get darkOrange => _createDarkTheme(
    name: 'برتقالي داكن',
    primary: const Color(0xFFFFCC80),
    secondary: const Color(0xFFFFB74D),
    primaryVariant: const Color(0xFFEF6C00),
    surface: const Color(0xFF1A150D),
    background: const Color(0xFF120D08),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على برتقالي فاتح
    onSecondary: Colors.black, // نص أسود على برتقالي فاتح
  );

  static ThemeData get darkDeepOrange => _createDarkTheme(
    name: 'برتقالي عميق داكن',
    primary: const Color(0xFFFFAB91),
    secondary: const Color(0xFFFF8A65),
    primaryVariant: const Color(0xFFD84315),
    surface: const Color(0xFF1A130D),
    background: const Color(0xFF120B08),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على برتقالي فاتح
    onSecondary: Colors.black, // نص أسود على برتقالي فاتح
  );

  static ThemeData get darkBrown => _createDarkTheme(
    name: 'بني داكن',
    primary: const Color(0xFFBCAAA4),
    secondary: const Color(0xFFA1887F),
    primaryVariant: const Color(0xFF5D4037),
    surface: const Color(0xFF1A1615),
    background: const Color(0xFF120F0E),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على بني فاتح
    onSecondary: Colors.black, // نص أسود على بني فاتح
  );

  static ThemeData get darkGrey => _createDarkTheme(
    name: 'رمادي داكن',
    primary: const Color(0xFFE0E0E0),
    secondary: const Color(0xFFBDBDBD),
    primaryVariant: const Color(0xFF616161),
    surface: const Color(0xFF1A1A1A),
    background: const Color(0xFF121212),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على رمادي فاتح
    onSecondary: Colors.black, // نص أسود على رمادي فاتح
  );

  static ThemeData get darkBlueGrey => _createDarkTheme(
    name: 'أزرق رمادي داكن',
    primary: const Color(0xFFB0BEC5),
    secondary: const Color(0xFF90A4AE),
    primaryVariant: const Color(0xFF37474F),
    surface: const Color(0xFF12171A),
    background: const Color(0xFF0C1013),
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أزرق رمادي فاتح
    onSecondary: Colors.black, // نص أسود على أزرق رمادي فاتح
  );

  static ThemeData get darkAmoled => _createDarkTheme(
    name: 'أسود عميق',
    primary: const Color(0xFF00838F),
    secondary: const Color(0xFF03DAC6),
    primaryVariant: const Color(0xFF006064),
    surface: Colors.black,
    background: Colors.black,
    onBackground: Colors.white,
    onPrimary: Colors.black, // نص أسود على أرجواني فاتح
    onSecondary: Colors.black, // نص أسود على تركواز فاتح
    brightness: Brightness.dark,
    elevation: 0.0,
  );

  // ============================ الدوال المساعدة ============================

  static ThemeData _createLightTheme({
    required String name,
    required Color primary,
    required Color secondary,
    required Color primaryVariant,
    required Color surface,
    required Color background,
    required Color onBackground,
    Color? onPrimary,
    Color? onSecondary,
  }) {
    return ThemeData.light().copyWith(
      // === المعلمات الأساسية ===
      brightness: Brightness.light,
      primaryColor: primary,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      cardColor: surface,
      disabledColor: onBackground.withValues(alpha: 0.38),

      // === تطبيق الاسم كخاصية مخصصة ===
      extensions: <ThemeExtension<dynamic>>[
        AppThemeInfo(name: name),
      ],

      // === AppBar ===
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: onBackground,
        elevation: 1,
        centerTitle: true,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: onBackground,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(
          color: onBackground.withValues(alpha: 0.8),
          size: 24,
        ),
        actionsIconTheme: IconThemeData(
          color: onBackground.withValues(alpha: 0.8),
          size: 24,
        ),
      ),

      // === ColorScheme ===
      colorScheme: ColorScheme.light(
        primary: primary,
        secondary: secondary,
        surface: surface,
        onPrimary: onPrimary ?? Colors.white,
        onSecondary: onSecondary ?? Colors.white,
        onSurface: onBackground,
        primaryContainer: primary.withValues(alpha: 0.12),
        secondaryContainer: secondary.withValues(alpha: 0.12),
        error: const Color(0xFFD32F2F),
        onError: Colors.white,
      ).copyWith(
        primaryContainer: primaryVariant,
      ),

      // === النصوص ===
      textTheme: TextTheme(
        displayLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 32,
          fontWeight: FontWeight.w800,
          color: onBackground,
          letterSpacing: -0.5,
        ),
        displayMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: onBackground,
          letterSpacing: -0.3,
        ),
        headlineLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: onBackground,
          letterSpacing: -0.2,
        ),
        headlineMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: onBackground,
        ),
        titleLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: onBackground,
        ),
        bodyLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: onBackground.withValues(alpha: 0.87),
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: onBackground.withValues(alpha: 0.6),
          height: 1.4,
        ),
        labelLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: onBackground,
        ),
        labelMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: onBackground.withValues(alpha: 0.6),
        ),
      ),

      // === الأزرار ===
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary ?? Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
          shadowColor: Colors.transparent,
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(color: primary.withValues(alpha: 0.3)),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      // === Bottom Navigation Bar ===
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: onBackground.withValues(alpha: 0.5),
        selectedLabelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          height: 1.5,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11,
          fontWeight: FontWeight.w400,
          height: 1.5,
        ),
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
        landscapeLayout: BottomNavigationBarLandscapeLayout.centered,
      ),

      // === حقول الإدخال ===
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: onBackground.withValues(alpha: 0.04),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: onBackground.withValues(alpha: 0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFD32F2F), width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFD32F2F), width: 2),
        ),
        hintStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: onBackground.withValues(alpha: 0.4),
        ),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: onBackground.withValues(alpha: 0.6),
        ),
        floatingLabelStyle: TextStyle(
          fontFamily: 'Cairo',
          color: primary,
          fontWeight: FontWeight.w600,
        ),
      ),

      // === الأيقونات ===
      iconTheme: IconThemeData(
        color: onBackground.withValues(alpha: 0.8),
        size: 24,
      ),

      // === Cards ===
      cardTheme: CardThemeData(
        color: surface,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        margin: EdgeInsets.zero,
      ),

      // === Dividers ===
      dividerTheme: DividerThemeData(
        color: onBackground.withValues(alpha: 0.12),
        thickness: 1,
        space: 0,
      ),

      // === Data Tables ===
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(
          onBackground.withValues(alpha: 0.04),
        ),
        dataRowColor: WidgetStatePropertyAll(Colors.transparent),
        dividerThickness: 1,
        dataTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: onBackground.withValues(alpha: 0.87),
        ),
        headingTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w600,
          color: onBackground.withValues(alpha: 0.6),
        ),
      ),

      // === Lists ===
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        tileColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        iconColor: onBackground.withValues(alpha: 0.6),
      ),

      // === Floating Action Button ===
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary ?? Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),

      // === Chip ===
      chipTheme: ChipThemeData(
        backgroundColor: primary.withValues(alpha: 0.12),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          color: primary,
          fontWeight: FontWeight.w500,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),

      // === Tab Bar ===
      tabBarTheme: TabBarThemeData(
        labelColor: primary,
        unselectedLabelColor: onBackground.withValues(alpha: 0.5),
        labelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w500,
          fontSize: 14,
        ),
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: primary, width: 3),
        ),
        indicatorSize: TabBarIndicatorSize.label,
      ),

      // === Progress Indicator ===
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: primary.withValues(alpha: 0.2),
        circularTrackColor: primary.withValues(alpha: 0.2),
      ),

      // === SnackBar ===
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surface,
        contentTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: onBackground,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ), dialogTheme: DialogThemeData(backgroundColor: surface),
    );
  }

  static ThemeData _createDarkTheme({
    required String name,
    required Color primary,
    required Color secondary,
    required Color primaryVariant,
    required Color surface,
    required Color background,
    required Color onBackground,
    Brightness brightness = Brightness.dark,
    double elevation = 4.0,
    Color? onPrimary,
    Color? onSecondary,
  }) {
    // تحديد لون النص المناسب بناءً على لون الخلفية
    final effectiveOnPrimary = onPrimary ??
        (primary.computeLuminance() > 0.4 ? Colors.black : Colors.white);
    final effectiveOnSecondary = onSecondary ??
        (secondary.computeLuminance() > 0.4 ? Colors.black : Colors.white);

    return ThemeData.dark().copyWith(
      // === المعلمات الأساسية ===
      brightness: brightness,
      primaryColor: primary,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      cardColor: surface,
      disabledColor: onBackground.withValues(alpha: 0.38),

      // === تطبيق الاسم كخاصية مخصصة ===
      extensions: <ThemeExtension<dynamic>>[
        AppThemeInfo(name: name),
      ],

      // === AppBar ===
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: onBackground,
        elevation: elevation,
        centerTitle: true,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: onBackground,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(
          color: onBackground.withValues(alpha: 0.8),
          size: 24,
        ),
        actionsIconTheme: IconThemeData(
          color: onBackground.withValues(alpha: 0.8),
          size: 24,
        ),
      ),

      // === ColorScheme ===
      colorScheme: ColorScheme.dark(
        primary: primary,
        secondary: secondary,
        surface: surface,
        onPrimary: effectiveOnPrimary,
        onSecondary: effectiveOnSecondary,
        onSurface: onBackground,
        primaryContainer: primary.withValues(alpha: 0.2),
        secondaryContainer: secondary.withValues(alpha: 0.2),
        error: const Color(0xFFCF6679),
        onError: Colors.black,
      ).copyWith(
        primaryContainer: primaryVariant,
      ),

      // === النصوص ===
      textTheme: TextTheme(
        displayLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 32,
          fontWeight: FontWeight.w800,
          color: onBackground,
          letterSpacing: -0.5,
        ),
        displayMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: onBackground,
          letterSpacing: -0.3,
        ),
        headlineLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: onBackground,
          letterSpacing: -0.2,
        ),
        headlineMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: onBackground,
        ),
        titleLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: onBackground,
        ),
        bodyLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: onBackground.withValues(alpha: 0.87),
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: onBackground.withValues(alpha: 0.6),
          height: 1.4,
        ),
        labelLarge: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: onBackground,
        ),
        labelMedium: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: onBackground.withValues(alpha: 0.6),
        ),
      ),

      // === الأزرار ===
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: effectiveOnPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
          shadowColor: Colors.transparent,
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(color: primary.withValues(alpha: 0.4)),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      // === Bottom Navigation Bar ===
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: onBackground.withValues(alpha: 0.5),
        selectedLabelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          height: 1.5,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11,
          fontWeight: FontWeight.w400,
          height: 1.5,
        ),
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
        landscapeLayout: BottomNavigationBarLandscapeLayout.centered,
      ),

      // === حقول الإدخال ===
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: onBackground.withValues(alpha: 0.08),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: onBackground.withValues(alpha: 0.2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFCF6679), width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFCF6679), width: 2),
        ),
        hintStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: onBackground.withValues(alpha: 0.4),
        ),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: onBackground.withValues(alpha: 0.6),
        ),
        floatingLabelStyle: TextStyle(
          fontFamily: 'Cairo',
          color: primary,
          fontWeight: FontWeight.w600,
        ),
      ),

      // === الأيقونات ===
      iconTheme: IconThemeData(
        color: onBackground.withValues(alpha: 0.8),
        size: 24,
      ),

      // === Cards ===
      cardTheme: CardThemeData(
        color: surface,
        elevation: elevation,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        margin: EdgeInsets.zero,
      ),

      // === Dividers ===
      dividerTheme: DividerThemeData(
        color: onBackground.withValues(alpha: 0.2),
        thickness: 1,
        space: 0,
      ),

      // === Data Tables ===
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(
          onBackground.withValues(alpha: 0.1),
        ),
        dataRowColor: WidgetStatePropertyAll(Colors.transparent),
        dividerThickness: 1,
        dataTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: onBackground.withValues(alpha: 0.87),
        ),
        headingTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w600,
          color: onBackground.withValues(alpha: 0.6),
        ),
      ),

      // === Lists ===
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        tileColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        iconColor: onBackground.withValues(alpha: 0.6),
      ),

      // === Floating Action Button ===
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: effectiveOnPrimary,
        elevation: elevation,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),

      // === Chip ===
      chipTheme: ChipThemeData(
        backgroundColor: primary.withValues(alpha: 0.2),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          color: primary,
          fontWeight: FontWeight.w500,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),

      // === Tab Bar ===
      tabBarTheme: TabBarThemeData(
        labelColor: primary,
        unselectedLabelColor: onBackground.withValues(alpha: 0.5),
        labelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w500,
          fontSize: 14,
        ),
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: primary, width: 3),
        ),
        indicatorSize: TabBarIndicatorSize.label,
      ),

      // === Progress Indicator ===
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: primary.withValues(alpha: 0.2),
        circularTrackColor: primary.withValues(alpha: 0.2),
      ),

      // === SnackBar ===
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surface,
        contentTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: onBackground,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ), dialogTheme: DialogThemeData(backgroundColor: surface),
    );
  }

  // ============================ قائمة الثيمات الكاملة ============================

  static Map<String, ThemeData> get lightThemes => {
    'red': lightRed,
    'pink': lightPink,
    'purple': lightPurple,
    'deepPurple': lightDeepPurple,
    'indigo': lightIndigo,
    'blue': lightBlue,
    'lightBlue': lightLightBlue,
    'cyan': lightCyan,
    'teal': lightTeal,
    'green': lightGreen,
    'lightGreen': lightLightGreen,
    'lime': lightLime,
    'yellow': lightYellow,
    'amber': lightAmber,
    'orange': lightOrange,
    'deepOrange': lightDeepOrange,
    'brown': lightBrown,
    'grey': lightGrey,
    'blueGrey': lightBlueGrey,
  };

  static Map<String, ThemeData> get darkThemes => {
    'red': darkRed,
    'pink': darkPink,
    'purple': darkPurple,
    'deepPurple': darkDeepPurple,
    'indigo': darkIndigo,
    'blue': darkBlue,
    'lightBlue': darkLightBlue,
    'cyan': darkCyan,
    'teal': darkTeal,
    'green': darkGreen,
    'lightGreen': darkLightGreen,
    'lime': darkLime,
    'yellow': darkYellow,
    'amber': darkAmber,
    'orange': darkOrange,
    'deepOrange': darkDeepOrange,
    'brown': darkBrown,
    'grey': darkGrey,
    'blueGrey': darkBlueGrey,
    'amoled': darkAmoled,
  };

  // ============================ الثيمات الافتراضية ============================

  static ThemeData get defaultLight => lightBlue;
  static ThemeData get defaultDark => darkBlue;

  // ============================ مساعد التبديل ============================

  static ThemeData getTheme({required bool isDarkMode, String themeName = 'blue'}) {
    final themes = isDarkMode ? darkThemes : lightThemes;
    return themes[themeName] ?? (isDarkMode ? defaultDark : defaultLight);
  }

  // ============================ الحصول على جميع أسماء الثيمات ============================

  static List<String> get lightThemeNames => lightThemes.keys.toList();
  static List<String> get darkThemeNames => darkThemes.keys.toList();
}

// ============================ امتداد مخصص لتخزين معلومات الثيم ============================

class AppThemeInfo extends ThemeExtension<AppThemeInfo> {
  final String name;

  const AppThemeInfo({required this.name});

  @override
  ThemeExtension<AppThemeInfo> copyWith({String? name}) {
    return AppThemeInfo(name: name ?? this.name);
  }

  @override
  ThemeExtension<AppThemeInfo> lerp(
      ThemeExtension<AppThemeInfo>? other,
      double t,
      ) {
    if (other is! AppThemeInfo) {
      return this;
    }
    return AppThemeInfo(name: other.name);
  }
}
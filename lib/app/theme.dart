import 'package:flutter/material.dart';

/// Design tokens for the WPS inspired chrome.
class Wps {
  Wps._();

  static const Color primary = Color(0xFF1B6FF3);
  static const Color primaryDark = Color(0xFF0F52C4);
  static const Color primarySoft = Color(0xFFE8F0FE);
  static const Color accentGreen = Color(0xFF13A05A);
  static const Color accentOrange = Color(0xFFF2994A);
  static const Color accentRed = Color(0xFFEB5757);

  static const Color chrome = Color(0xFFFFFFFF);
  static const Color ribbon = Color(0xFFF7F8FA);
  static const Color ribbonHover = Color(0xFFECEFF4);
  static const Color canvas = Color(0xFFEDEFF3);
  static const Color paper = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE4E7EC);
  static const Color borderStrong = Color(0xFFD2D8E2);
  static const Color text = Color(0xFF1F2329);
  static const Color textSecondary = Color(0xFF5B6470);
  static const Color textTertiary = Color(0xFF8F97A3);

  static const Color gridHeader = Color(0xFFF5F7FA);
  static const Color gridLine = Color(0xFFDCE1E8);
  static const Color gridHeaderActive = Color(0xFFE8F0FE);

  static const double ribbonHeight = 94;
  static const double tabStripHeight = 34;

  /// UI 默认字体。字体文件随包分发（见 pubspec 的 fonts 段）。
  static const String uiFont = 'HarmonyOS Sans SC';

  /// 系统里可能存在的同族字体，作为兜底：万一某个平台加载不到随包字体，
  /// 也不会退到 Times 之类的衬线体。
  static const List<String> uiFontFallback = <String>[
    'HarmonyOS Sans',
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans SC',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
    'WenQuanYi Micro Hei',
    'sans-serif',
  ];

  static const List<String> fonts = <String>[
    'HarmonyOS Sans SC',
    '宋体',
    '微软雅黑',
    '黑体',
    '楷体',
    '仿宋',
    '等线',
    'Arial',
    'Calibri',
    'Times New Roman',
    'Georgia',
    'Consolas',
    'Courier New',
  ];

  static const List<String> fontSizes = <String>[
    '9',
    '10',
    '10.5',
    '11',
    '12',
    '14',
    '16',
    '18',
    '20',
    '22',
    '24',
    '28',
    '32',
    '36',
    '42',
    '48',
    '54',
    '72',
  ];

  /// WPS-ish theme colours offered by the colour pickers.
  static const List<int> swatches = <int>[
    0xFF000000,
    0xFF404040,
    0xFF7F7F7F,
    0xFFBFBFBF,
    0xFFE7E6E6,
    0xFFFFFFFF,
    0xFF1F3864,
    0xFF2F5597,
    0xFF1B6FF3,
    0xFF5B9BD5,
    0xFF9DC3E6,
    0xFFDEEBF7,
    0xFF375623,
    0xFF548235,
    0xFF13A05A,
    0xFF70AD47,
    0xFFA9D08E,
    0xFFE2EFDA,
    0xFF843C0C,
    0xFFC55A11,
    0xFFF2994A,
    0xFFFFC000,
    0xFFFFD966,
    0xFFFFF2CC,
    0xFF7B2C2C,
    0xFFC00000,
    0xFFEB5757,
    0xFFFF7C7C,
    0xFFFFC7CE,
    0xFFFCE4E4,
    0xFF3B1E54,
    0xFF7030A0,
    0xFF9B51E0,
    0xFFB48CF2,
    0xFFD9C2F0,
    0xFFEDE3F8,
  ];

  static const List<int> fills = <int>[
    0xFFFFFFFF,
    0xFFF2F2F2,
    0xFFD9D9D9,
    0xFFBFBFBF,
    0xFF808080,
    0xFFE8F0FE,
    0xFFD6E4FF,
    0xFFB7D0FF,
    0xFF1B6FF3,
    0xFF0F52C4,
    0xFFE6F5EC,
    0xFFC8EAD6,
    0xFF13A05A,
    0xFFFFF4E5,
    0xFFF2994A,
    0xFFFDE8E8,
    0xFFEB5757,
    0xFFF3E8FD,
    0xFF9B51E0,
    0xFF1F2329,
  ];

  static TextStyle base({
    double size = 13,
    FontWeight weight = FontWeight.w400,
    Color color = Wps.text,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: 1.35,
      fontFamily: uiFont,
      fontFamilyFallback: uiFontFallback,
    );
  }

  /// Applies the UI font (plus its fallback chain) to every text role.
  /// [TextTheme.apply] cannot carry a fallback list in this Flutter version.
  static TextTheme themedText(TextTheme t) {
    TextStyle? s(TextStyle? style) => style?.copyWith(
          fontFamily: uiFont,
          fontFamilyFallback: uiFontFallback,
          color: text,
        );
    return TextTheme(
      displayLarge: s(t.displayLarge),
      displayMedium: s(t.displayMedium),
      displaySmall: s(t.displaySmall),
      headlineLarge: s(t.headlineLarge),
      headlineMedium: s(t.headlineMedium),
      headlineSmall: s(t.headlineSmall),
      titleLarge: s(t.titleLarge),
      titleMedium: s(t.titleMedium),
      titleSmall: s(t.titleSmall),
      bodyLarge: s(t.bodyLarge),
      bodyMedium: s(t.bodyMedium),
      bodySmall: s(t.bodySmall),
      labelLarge: s(t.labelLarge),
      labelMedium: s(t.labelMedium),
      labelSmall: s(t.labelSmall),
    );
  }

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: false,
      fontFamily: uiFont,
      primaryColor: primary,
      scaffoldBackgroundColor: chrome,
      colorScheme: const ColorScheme.light(
        primary: primary,
        secondary: accentGreen,
        surface: chrome,
      ),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
    );
    return base.copyWith(
      textTheme: themedText(base.textTheme),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: const Color(0xF0000000),
          borderRadius: BorderRadius.circular(4),
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontFamily: uiFont,
          fontFamilyFallback: uiFontFallback,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: MaterialStateProperty.all(8),
        radius: const Radius.circular(4),
        thumbColor: MaterialStateProperty.all(const Color(0x33000000)),
      ),
      dividerTheme:
          const DividerThemeData(color: border, thickness: 1, space: 1),
    );
  }
}

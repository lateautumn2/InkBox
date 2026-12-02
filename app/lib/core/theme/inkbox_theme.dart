import 'package:material_ui/material_ui.dart';

/// Global application color theme preference (Crisp Ink & Mineral Paper).
enum InkBoxThemePreference {
  crispLight,
  darkTheater,
  oledBlack,
  system,
  inkWash,
  xuanWhite,
  xuanInk,
}

/// Built-in 5 paper palettes for the book reader engine.
enum BookPaperTheme {
  white(
    label: '素白',
    background: Color(0xFFFFFFFF),
    foreground: Color(0xFF1A1C20),
    secondary: Color(0xFF7A808B),
    highlight: Color(0xFFFFE082),
  ),
  parchment(
    label: '轻象牙',
    background: Color(0xFFF7F6F2),
    foreground: Color(0xFF232529),
    secondary: Color(0xFF7B7E85),
    highlight: Color(0xFFFBE192),
  ),
  sage(
    label: '青瓷',
    background: Color(0xFFEAF2EC),
    foreground: Color(0xFF1E2D24),
    secondary: Color(0xFF5F7366),
    highlight: Color(0xFFBDE2C3),
  ),
  dark(
    label: '墨灰夜',
    background: Color(0xFF1A1D22),
    foreground: Color(0xFFCED3DB),
    secondary: Color(0xFF7B8290),
    highlight: Color(0xFF3A4E66),
  ),
  oled(
    label: '纯黑夜',
    background: Color(0xFF000000),
    foreground: Color(0xFFADB3BE),
    secondary: Color(0xFF5E6572),
    highlight: Color(0xFF2C3B4D),
  ),
  inkWash(
    label: '宣纸',
    background: Color(0xFFF3EEE2),
    foreground: Color(0xFF2C2C25),
    secondary: Color(0xFF686658),
    highlight: Color(0xFFE9C2AF),
  ),
  xuanInk(
    label: '玄墨',
    background: Color(0xFF151515),
    foreground: Color(0xFFE3E1DC),
    secondary: Color(0xFFAAA8A3),
    highlight: Color(0xFF5D3632),
  );

  const BookPaperTheme({
    required this.label,
    required this.background,
    required this.foreground,
    required this.secondary,
    required this.highlight,
  });

  final String label;
  final Color background;
  final Color foreground;
  final Color secondary;
  final Color highlight;

  bool get isNight => this == dark || this == oled || this == xuanInk;
}

/// Semantic design tokens for InkBox (Material Design 3 + Ink Paper palettes).
@immutable
class InkBoxTokens extends ThemeExtension<InkBoxTokens> {
  const InkBoxTokens({
    required this.canvasBg,
    required this.cardSurface,
    required this.surfaceVariant,
    required this.subtleBorder,
    required this.inkPrimary,
    required this.inkMuted,
    required this.accentPrimary,
    required this.accentSoft,
    required this.accentWarm,
    required this.statusOk,
    required this.cardRadius,
    this.inkMenu = false,
  });

  final Color canvasBg;
  final Color cardSurface;
  final Color surfaceVariant;
  final Color subtleBorder;
  final Color inkPrimary;
  final Color inkMuted;
  final Color accentPrimary;
  final Color accentSoft;
  final Color accentWarm;
  final Color statusOk;
  final double cardRadius;
  final bool inkMenu;

  static InkBoxTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<InkBoxTokens>();
    assert(ext != null, 'InkBoxTokens must be registered on ThemeData');
    return ext!;
  }

  @override
  InkBoxTokens copyWith({
    Color? canvasBg,
    Color? cardSurface,
    Color? surfaceVariant,
    Color? subtleBorder,
    Color? inkPrimary,
    Color? inkMuted,
    Color? accentPrimary,
    Color? accentSoft,
    Color? accentWarm,
    Color? statusOk,
    double? cardRadius,
    bool? inkMenu,
  }) {
    return InkBoxTokens(
      canvasBg: canvasBg ?? this.canvasBg,
      cardSurface: cardSurface ?? this.cardSurface,
      surfaceVariant: surfaceVariant ?? this.surfaceVariant,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkMuted: inkMuted ?? this.inkMuted,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentSoft: accentSoft ?? this.accentSoft,
      accentWarm: accentWarm ?? this.accentWarm,
      statusOk: statusOk ?? this.statusOk,
      cardRadius: cardRadius ?? this.cardRadius,
      inkMenu: inkMenu ?? this.inkMenu,
    );
  }

  @override
  InkBoxTokens lerp(ThemeExtension<InkBoxTokens>? other, double t) {
    if (other is! InkBoxTokens) return this;
    return InkBoxTokens(
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      surfaceVariant: Color.lerp(surfaceVariant, other.surfaceVariant, t)!,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentWarm: Color.lerp(accentWarm, other.accentWarm, t)!,
      statusOk: Color.lerp(statusOk, other.statusOk, t)!,
      cardRadius: cardRadius + (other.cardRadius - cardRadius) * t,
      inkMenu: t < 0.5 ? inkMenu : other.inkMenu,
    );
  }
}

class InkBoxTheme {
  static const Color slateInkLight = Color(0xFF2F5C8F);
  static const Color slateInkDark = Color(0xFF6FA4E0);
  static const Color vermilionLight = Color(0xFFCF4B40);
  static const Color vermilionDark = Color(0xFFE86A60);

  static ThemeData light({
    Color? dynamicSeedColor,
    bool inkWash = false,
    bool xuan = false,
  }) {
    final dynamicScheme = !inkWash && !xuan && dynamicSeedColor != null
        ? ColorScheme.fromSeed(
            seedColor: dynamicSeedColor,
            brightness: Brightness.light,
          )
        : null;
    final accent = xuan
        ? const Color(0xFF35332F)
        : inkWash
        ? const Color(0xFF455B51)
        : dynamicScheme?.primary ?? slateInkLight;
    final accentSoft = xuan
        ? const Color(0xFFE6E3DD)
        : inkWash
        ? const Color(0xFFDEE5D8)
        : dynamicScheme?.primaryContainer ?? const Color(0xFFE3ECF6);

    final baseTokens = InkBoxTokens(
      canvasBg: const Color(0xFFFAFAFB),
      cardSurface: const Color(0xFFFFFFFF),
      surfaceVariant: const Color(0xFFE9ECF1),
      subtleBorder: const Color(0x14161A22),
      inkPrimary: const Color(0xFF15171C),
      inkMuted: const Color(0xFF636A76),
      accentPrimary: accent,
      accentSoft: accentSoft,
      accentWarm: vermilionLight,
      statusOk: const Color(0xFF248A62),
      cardRadius: 12,
      inkMenu: xuan,
    );
    final tokens = inkWash
        ? baseTokens.copyWith(
            canvasBg: const Color(0xFFF3EEE2),
            cardSurface: const Color(0xFFFFFBF1),
            surfaceVariant: const Color(0xFFEBE4D5),
            subtleBorder: const Color(0xFFDCD3C2),
            inkPrimary: const Color(0xFF2C2C25),
            inkMuted: const Color(0xFF686658),
            accentWarm: const Color(0xFFA44739),
            statusOk: const Color(0xFF4B654E),
          )
        : xuan
        ? baseTokens.copyWith(
            canvasBg: const Color(0xFFF7F6F2),
            cardSurface: const Color(0xFFFCFBF8),
            surfaceVariant: const Color(0xFFECE9E3),
            subtleBorder: const Color(0x252C2B26),
            inkPrimary: const Color(0xFF161615),
            inkMuted: const Color(0xFF5E5B55),
            accentWarm: const Color(0xFFB23A2E),
          )
        : baseTokens;

    final colorScheme = (dynamicScheme ??
            ColorScheme.fromSeed(
              seedColor: accent,
              brightness: Brightness.light,
            ))
        .copyWith(
      primary: accent,
      secondary: tokens.accentWarm,
      surface: tokens.cardSurface,
      surfaceContainerLowest: tokens.canvasBg,
      surfaceContainerLow: tokens.cardSurface,
      surfaceContainer: tokens.surfaceVariant,
      surfaceContainerHigh: tokens.surfaceVariant,
      surfaceContainerHighest: tokens.surfaceVariant,
      outlineVariant: tokens.subtleBorder,
      onSurface: tokens.inkPrimary,
      onSurfaceVariant: tokens.inkMuted,
      onPrimary: xuan ? tokens.cardSurface : null,
      onPrimaryContainer: xuan ? tokens.inkPrimary : null,
      primaryContainer: xuan ? tokens.accentSoft : null,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvasBg,
      extensions: [tokens],
      dividerColor: tokens.subtleBorder,
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.canvasBg,
        foregroundColor: tokens.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: tokens.cardSurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          side: BorderSide(color: tokens.subtleBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: tokens.accentSoft,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.accentPrimary : tokens.inkMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: tokens.cardSurface,
        indicatorColor: tokens.accentSoft,
        selectedLabelTextStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: tokens.accentPrimary,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: tokens.inkMuted,
        ),
      ),
      filledButtonTheme: xuan ? _inkFilledButtons(tokens) : null,
      outlinedButtonTheme: xuan ? _inkOutlinedButtons(tokens) : null,
      sliderTheme: SliderThemeData(
        activeTrackColor: tokens.accentPrimary,
        inactiveTrackColor: xuan ? tokens.inkMuted.withValues(alpha: .40) : tokens.surfaceVariant,
        thumbColor: tokens.accentPrimary,
        overlayColor: tokens.accentPrimary.withValues(alpha: 0.14),
        trackHeight: xuan ? 1.5 : 3.5,
        trackShape: xuan ? const RoundedRectSliderTrackShape() : null,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: tokens.inkPrimary,
        contentTextStyle: TextStyle(
          fontSize: 12.5,
          color: tokens.cardSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surfaceVariant.withValues(alpha: 0.72),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.accentPrimary, width: 1.5),
        ),
      ),
      textTheme: Typography.material2021().black.apply(
            bodyColor: tokens.inkPrimary,
            displayColor: tokens.inkPrimary,
          ),
    );
  }

  static ThemeData dark({
    bool oled = false,
    bool xuan = false,
    Color? dynamicSeedColor,
  }) {
    final dynamicScheme = !xuan && dynamicSeedColor != null
        ? ColorScheme.fromSeed(
            seedColor: dynamicSeedColor,
            brightness: Brightness.dark,
          )
        : null;
    final accent = xuan
        ? const Color(0xFFECEAE4)
        : dynamicScheme?.primary ?? slateInkDark;
    final accentSoft = xuan
        ? const Color(0xFF383733)
        : dynamicScheme?.primaryContainer ??
              (oled ? const Color(0xFF1A283A) : const Color(0xFF1F2F43));

    final baseTokens = InkBoxTokens(
      canvasBg: oled ? const Color(0xFF000000) : const Color(0xFF101216),
      cardSurface: oled ? const Color(0xFF0D0F13) : const Color(0xFF181B21),
      surfaceVariant: oled ? const Color(0xFF171A21) : const Color(0xFF222630),
      subtleBorder:
          oled ? const Color(0x1CFFFFFF) : const Color(0x17FFFFFF),
      inkPrimary: oled ? const Color(0xFFE4E6EB) : const Color(0xFFECEDF0),
      inkMuted: oled ? const Color(0xFF838A98) : const Color(0xFF9198A6),
      accentPrimary: accent,
      accentSoft: accentSoft,
      accentWarm: vermilionDark,
      statusOk: const Color(0xFF4DC191),
      cardRadius: 12,
      inkMenu: xuan,
    );
    final tokens = xuan
        ? baseTokens.copyWith(
            canvasBg: const Color(0xFF151514),
            cardSurface: const Color(0xFF222220),
            surfaceVariant: const Color(0xFF30302E),
            subtleBorder: const Color(0x2EFFFFFF),
            inkPrimary: const Color(0xFFF0EFEB),
            inkMuted: const Color(0xFFB6B3AB),
            accentWarm: const Color(0xFFCF5A4B),
          )
        : baseTokens;

    final colorScheme =
        (dynamicScheme ??
                ColorScheme.fromSeed(
                  seedColor: accent,
                  brightness: Brightness.dark,
                ))
            .copyWith(
              primary: accent,
              secondary: tokens.accentWarm,
              surface: tokens.cardSurface,
              surfaceContainerLowest: tokens.canvasBg,
              surfaceContainerLow: tokens.cardSurface,
              surfaceContainer: tokens.surfaceVariant,
              surfaceContainerHigh: tokens.surfaceVariant,
              surfaceContainerHighest: tokens.surfaceVariant,
              outlineVariant: tokens.subtleBorder,
              onSurface: tokens.inkPrimary,
              onSurfaceVariant: tokens.inkMuted,
              onPrimary: xuan ? tokens.cardSurface : null,
              onPrimaryContainer: xuan ? tokens.inkPrimary : null,
              primaryContainer: xuan ? tokens.accentSoft : null,
            );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvasBg,
      extensions: [tokens],
      dividerColor: tokens.subtleBorder,
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.canvasBg,
        foregroundColor: tokens.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: tokens.cardSurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          side: BorderSide(color: tokens.subtleBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tokens.cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: tokens.accentSoft,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.accentPrimary : tokens.inkMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: tokens.cardSurface,
        indicatorColor: tokens.accentSoft,
        selectedLabelTextStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: tokens.accentPrimary,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: tokens.inkMuted,
        ),
      ),
      filledButtonTheme: xuan ? _inkFilledButtons(tokens) : null,
      outlinedButtonTheme: xuan ? _inkOutlinedButtons(tokens) : null,
      sliderTheme: SliderThemeData(
        activeTrackColor: tokens.accentPrimary,
        inactiveTrackColor: xuan ? tokens.inkMuted.withValues(alpha: .40) : tokens.surfaceVariant,
        thumbColor: tokens.accentPrimary,
        overlayColor: tokens.accentPrimary.withValues(alpha: 0.14),
        trackHeight: xuan ? 1.5 : 3.5,
        trackShape: xuan ? const RoundedRectSliderTrackShape() : null,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: tokens.inkPrimary,
        contentTextStyle: TextStyle(
          fontSize: 12.5,
          color: tokens.cardSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surfaceVariant.withValues(alpha: 0.72),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.accentPrimary, width: 1.5),
        ),
      ),
      textTheme: Typography.material2021().white.apply(
            bodyColor: tokens.inkPrimary,
            displayColor: tokens.inkPrimary,
          ),
    );
  }

  static const _inkButtonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(5)),
  );

  static FilledButtonThemeData _inkFilledButtons(InkBoxTokens tokens) =>
      FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.inkPrimary,
          foregroundColor: tokens.cardSurface,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: _inkButtonShape,
          textStyle: Typography.material2021().black.labelLarge?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  static OutlinedButtonThemeData _inkOutlinedButtons(InkBoxTokens tokens) =>
      OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.inkPrimary,
          side: BorderSide(color: tokens.inkMuted.withValues(alpha: .40)),
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: _inkButtonShape,
          textStyle: Typography.material2021().black.labelLarge?.copyWith(fontSize: 13),
        ),
      );
}

import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Escala tipográfica estandarizada para PasaKi.
/// Diseñada con foco en legibilidad de montos, jerarquía visual y contraste contable.
class AppTypography {
  // =========================================================================
  // 1. CIFRAS Y MONTOS DESTACADOS (Fintech Tabular Figures)
  // =========================================================================
  /// Monto principal de cartera / balance en tarjetas destacadas (ej: 45.000,00)
  static const TextStyle displayAmount = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w800,
    color: AppColors.textPrimary,
    letterSpacing: -0.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Monto secundario o de tarjeta mediana (ej: 12.500,00)
  static const TextStyle headlineAmount = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    letterSpacing: -0.3,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Montos en listas, filas de kardex y transacciones (ej: 4.000,00)
  static const TextStyle titleAmount = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Estilo para el prefijo monetario "Bs" que acompaña a los montos destacados
  static const TextStyle currencyPrefix = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: AppColors.textSecondary,
    letterSpacing: 0.5,
  );

  // =========================================================================
  // 2. ENCABEZADOS Y TÍTULOS DE SECCIÓN
  // =========================================================================
  /// Título de pantallas en AppBar
  static const TextStyle appTitle = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    color: Colors.white,
    letterSpacing: 0.2,
  );

  /// Título de sección (ej: "Préstamos Activos", "Detalle de Cuotas")
  static const TextStyle sectionTitle = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    letterSpacing: -0.2,
  );

  /// Título de tarjetas o elementos de lista
  static const TextStyle cardTitle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  // =========================================================================
  // 3. CUERPO DE TEXTO Y FORMULARIOS
  // =========================================================================
  static const TextStyle bodyLarge = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodySecondary = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  // =========================================================================
  // 4. METADATOS, BADGES Y ETIQUETAS
  // =========================================================================
  /// Etiquetas en mayúsculas pequeñas (ej: "CAPITAL PENDIENTE", "TOTAL EN CALLE")
  static const TextStyle overline = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: AppColors.textSecondary,
    letterSpacing: 0.8,
  );

  /// Texto dentro de chips y badges de estado (ej: "AL DÍA", "EN CUSTODIA")
  static const TextStyle badge = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.3,
  );

  /// Fechas, leyendas y textos de ayuda
  static const TextStyle caption = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: AppColors.textMuted,
  );
}

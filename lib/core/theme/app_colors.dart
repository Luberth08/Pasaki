import 'package:flutter/material.dart';

/// Sistema de colores semánticos "Emerald Executive" para PasaKi.
/// Diseñado para garantizar consistencia visual, jerarquía y significado contable claro.
class AppColors {
  // =========================================================================
  // 1. IDENTIDAD DE MARCA Y ESTRUCTURA PRINCIPAL (Esmeralda Profundo)
  // =========================================================================
  static const Color primary = Color(0xFF0D5C56); // Esmeralda institucional profundo
  static const Color primaryLight = Color(0xFF0E766E); // Esmeralda vibrante
  static const Color primaryDark = Color(0xFF083B37); // Bosque nocturno
  static const Color primaryContainer = Color(0xFFCCFBF1); // Fondo suave esmeralda mentolado
  static const Color onPrimaryContainer = Color(0xFF0F4A45);

  // Acento y estados positivos generales
  static const Color accent = Color(0xFF059669); // Menta viva
  static const Color accentLight = Color(0xFFD1FAE5); // Fondo menta suave

  // =========================================================================
  // 2. OPERACIONES Y MOVIMIENTOS CONTABLES (Tarjetas y Badges)
  // =========================================================================
  // Pagos / Amortizaciones (Entrada de dinero)
  static const Color pago = Color(0xFF059669);
  static const Color pagoContainer = Color(0xFFD1FAE5);
  static const Color onPago = Color(0xFF065F46);

  // Desembolsos (Salida de capital)
  static const Color desembolso = Color(0xFF0284C7); // Azul zafiro
  static const Color desembolsoContainer = Color(0xFFE0F2FE);
  static const Color onDesembolso = Color(0xFF075985);

  // Interés Devengado / Vencimientos (Cálculo temporal)
  static const Color interes = Color(0xFFD97706); // Ámbar dorado
  static const Color interesContainer = Color(0xFFFEF3C7);
  static const Color onInteres = Color(0xFF92400E);

  // Capitalización de Interés (Fusión contable)
  static const Color capitalizacion = Color(0xFF7C3AED); // Amatista refinado
  static const Color capitalizacionContainer = Color(0xFFEDE9FE);
  static const Color onCapitalizacion = Color(0xFF5B21B6);

  // Ajuste Manual de Balance (Corrección de saldos)
  static const Color ajuste = Color(0xFF0891B2); // Cian petrolero
  static const Color ajusteContainer = Color(0xFFCFFAFE);
  static const Color onAjuste = Color(0xFF155E75);

  // Renegociación / Reestructuración (Modificación de contrato)
  static const Color reestructuracion = Color(0xFF2563EB); // Cobalto
  static const Color reestructuracionContainer = Color(0xFFDBEAFE);
  static const Color onReestructuracion = Color(0xFF1E40AF);

  // Condonación de Interés (Beneficio o perdón)
  static const Color condonacion = Color(0xFF9333EA); // Púrpura orquídea
  static const Color condonacionContainer = Color(0xFFF3E8FF);
  static const Color onCondonacion = Color(0xFF6B21A8);

  // =========================================================================
  // 3. SEMÁFORO DE RIESGO Y ESTADOS DEL PRÉSTAMO
  // =========================================================================
  static const Color alDia = Color(0xFF059669);
  static const Color alDiaLight = Color(0xFFD1FAE5);

  static const Color advertencia = Color(0xFFD97706);
  static const Color advertenciaLight = Color(0xFFFEF3C7);

  static const Color mora = Color(0xFFE11D48); // Rojo carmesí de riesgo
  static const Color moraLight = Color(0xFFFFE4E6);
  static const Color onMora = Color(0xFF9F1239);

  static const Color liquidado = Color(0xFF64748B); // Gris pizarra neutral
  static const Color liquidadoLight = Color(0xFFF1F5F9);

  // =========================================================================
  // 4. GARANTÍAS FÍSICAS (PRENDAS EN CUSTODIA)
  // =========================================================================
  static const Color custodia = Color(0xFFD97706); // En resguardo
  static const Color custodiaLight = Color(0xFFFEF3C7);

  static const Color devuelta = Color(0xFF059669); // Entregada al deudor
  static const Color devueltaLight = Color(0xFFD1FAE5);

  static const Color ejecutada = Color(0xFFE11D48); // Liquidada por incumplimiento
  static const Color ejecutadaLight = Color(0xFFFFE4E6);

  // =========================================================================
  // 5. SUPERFICIES, BORDES Y NEUTROS (Alto contraste y confort visual)
  // =========================================================================
  static const Color background = Color(0xFFF8FAFC); // Slate ultraclaro
  static const Color surface = Colors.white;
  static const Color surfaceSubtle = Color(0xFFF1F5F9);
  static const Color surfaceElevated = Color(0xFFFFFFFF);

  static const Color border = Color(0xFFE2E8F0);
  static const Color borderStrong = Color(0xFFCBD5E1);
  static const Color divider = Color(0xFFE2E8F0);

  // =========================================================================
  // 6. JERARQUÍA DE TEXTOS (Legibilidad de cifras)
  // =========================================================================
  static const Color textPrimary = Color(0xFF0F172A); // Casi negro pizarra
  static const Color textSecondary = Color(0xFF475569); // Pizarra medio
  static const Color textMuted = Color(0xFF94A3B8); // Pizarra atenuado
}

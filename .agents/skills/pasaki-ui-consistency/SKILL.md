---
name: pasaki-ui-consistency
description: >-
  Guía y especificación estricta de coherencia, diseño visual, tokens y patrones UI/UX
  para el desarrollo de pantallas y componentes en la aplicación Flutter Pasaki.
  Activar SIEMPRE que se cree, modifique, rediseñe o pula una pantalla, diálogo,
  formulario, botón, barra de búsqueda, AppBar o modal en Pasaki.
---

# Pasaki UI/UX Design System & Consistency Guide

Esta skill define la verdad canónica de diseño, componentes visuales, ergonomía y UX en **Pasaki**.
El objetivo es erradicar inconsistencias visuales, comportamientos dispares o pérdida de patrones ya acordados.

---

## 1. Cabeceras de Pantalla (AppBar Institucional con Degradado)

Toda pantalla principal o secundaria de navegación con `Scaffold` debe implementar el AppBar con el degradado de marca institucional.

```dart
appBar: AppBar(
  backgroundColor: Colors.transparent,
  elevation: 0,
  flexibleSpace: Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [AppColors.primaryDark, AppColors.primary],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
  ),
  leading: IconButton(
    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
    tooltip: null,
    hoverColor: Colors.transparent,
    focusColor: Colors.transparent,
    splashColor: Colors.white24,
    highlightColor: Colors.white12,
    onPressed: () => Navigator.of(context).maybePop(),
  ),
  title: const Text(
    'Título de Pantalla',
    style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
  ),
  centerTitle: true,
  actions: [
    // Acciones secundarias con hoverColor: Colors.transparent
  ],
)
```

---

## 2. Supresión de Efectos Hover en Desktop y Web

**Regla de oro:** La app tiene estética móvil refinada. En desktop/web, los fondos grises o cambios de tono molestos al pasar el puntero (*hover overlays*) quedan terminantemente prohibidos.

- En todo `InkWell`, `IconButton` y campos con `InputDecoration`:
  - `hoverColor: Colors.transparent`
  - `focusColor: Colors.transparent`
- **Nota técnica sobre `TextButton`, `OutlinedButton`, `ElevatedButton`:** `styleFrom(...)` no acepta `hoverColor` ni `focusColor` como parámetros con nombre (da error de compilación). Para suprimir overlays en botones de Material se configura mediante `overlayColor` o se delega a `InkWell`/`IconButton`. Nunca pasar `hoverColor` dentro de `styleFrom`.
- Efectos de toque (*ripple/splash*):
  - Fondos oscuros/primarios: `splashColor: Colors.white24`, `highlightColor: Colors.white12`.
  - Fondos claros/blancos: `splashColor: AppColors.primary.withValues(alpha: 0.15)`, `highlightColor: AppColors.primary.withValues(alpha: 0.08)`.

---

## 3. Barras de Búsqueda y Botón de Filtros

### 3.1. Buscador Estandarizado (48 px)
El contenedor exterior controla el estado de foco mediante un `FocusNode` para evitar dobles bordes o desfasajes de curvatura con el tema global:

```dart
Widget _buildSearchBar() {
  final bool enfocado = _searchFocusNode.hasFocus;

  return Container(
    height: 48,
    decoration: BoxDecoration(
      color: AppColors.surfaceSubtle,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: enfocado ? AppColors.primary : AppColors.border,
        width: enfocado ? 1.5 : 1.0,
      ),
    ),
    child: Center(
      child: TextField(
        controller: _searchCtrl,
        focusNode: _searchFocusNode,
        maxLength: 60,
        onChanged: _onSearchChanged,
        style: const TextStyle(fontSize: 14.5, color: AppColors.primaryDark),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          fillColor: Colors.transparent,
          hoverColor: Colors.transparent,
          counterText: '',
          hintText: 'Buscar...',
          hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
          prefixIcon: const Icon(Icons.search_rounded, color: AppColors.primary, size: 22),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          suffixIcon: _buscando
              ? const Padding(
                  padding: EdgeInsets.all(13),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                  ),
                )
              : (_searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textSecondary),
                      hoverColor: Colors.transparent,
                      focusColor: Colors.transparent,
                      onPressed: () {
                        _searchCtrl.clear();
                        _onSearchChanged('');
                      },
                    )
                  : null),
        ),
      ),
    ),
  );
}
```

### 3.2. Botón de Filtros Integrado (48×48 px)
Debe coincidir en altura (48 px), radio (14 px) y grosor de bordes (1.0 reposo / 1.5 activo):

```dart
Widget _buildBotonFiltros({required bool activo, required VoidCallback onTap}) {
  return Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      color: activo ? AppColors.accentLight : AppColors.surfaceSubtle,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: activo ? AppColors.primary : AppColors.border,
        width: activo ? 1.5 : 1.0,
      ),
    ),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashColor: AppColors.primary.withValues(alpha: 0.15),
        highlightColor: AppColors.primary.withValues(alpha: 0.08),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              Icons.tune_rounded,
              color: activo ? AppColors.primary : AppColors.textSecondary,
              size: 22,
            ),
            if (activo)
              Positioned(
                top: 9,
                right: 9,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
```

---

## 4. Cápsulas de Filtrado Rápido y Selección

Las cápsulas independientes (tabs superiores, criterios de ordenamiento o estados de cartera) comparten un estilo idéntico:

- **No seleccionada:**
  - Fondo: `Colors.white`
  - Borde: `Border.all(color: AppColors.border, width: 1.0)`
  - Texto: `AppColors.textSecondary`, `FontWeight.w500`, `fontSize: 13`
  - Ícono: `AppColors.textSecondary`, `size: 17`
- **Seleccionada:**
  - Fondo: `AppColors.primaryContainer.withValues(alpha: 0.45)`
  - Borde: `Border.all(color: AppColors.primary, width: 1.5)`
  - Texto: `AppColors.primaryDark`, `FontWeight.bold`, `fontSize: 13`
  - Ícono: `AppColors.primary`, `size: 17`
- **Geometría:** `BorderRadius.circular(12)`. Padding: `horizontal: 14, vertical: 10`.

---

## 5. Toggles Segmentados Continuos (Forma de Píldora Unificada)

Para alternadores binarios (Ascendente/Descendente, Simple/Compuesto) que deban verse como una sola píldora unificada (sin espacios):

- Altura total: `42 px`.
- Radio en extremos: `BorderRadius.horizontal(left: Radius.circular(12))` y `BorderRadius.horizontal(right: Radius.circular(12))`.
- **Mitad seleccionada:** `Border.all(color: AppColors.primary, width: 1.5)` completo (su lado vertical interno sirve como línea divisoria verde nítida), fondo `AppColors.primaryContainer.withValues(alpha: 0.45)`, texto e ícono verde oscuro en negrita.
- **Mitad no seleccionada:** Fondo `Colors.white`, bordes exteriores grises de 1.0 px (`top`, `bottom` y el lateral exterior), omitiendo el borde interior para hacer tope perfecto con el borde verde del activo.
- **Sin checkmarks:** Usar únicamente los íconos representativos (ej. flechas vectoriales `Icons.arrow_upward_rounded` / `Icons.arrow_downward_rounded`).
- **Mensaje contextual al pie:** Bloque inferior con `AppColors.surfaceSubtle`, borde de 0.6 opacidad, radio 10 y `Icons.info_outline_rounded` explicando la acción seleccionada (*«De la A a la Z»*, etc.).

---

## 6. Listados y Filas Internas (Patrón de Filas de Importación)

Dentro de tarjetas blancas o agrupadores (`_buildCardContenedor`):
- **NO usar cajas grises flotantes separadas con margen** para cada elemento hijo.
- Usar filas unificadas dentro del cuerpo blanco, separadas por `const Divider(height: 1, color: AppColors.divider)`.
- **Ícono temático izquierdo:** Círculo de 32-34 px con fondo `AppColors.primaryContainer.withValues(alpha: 0.5)` e ícono de 16 px en `AppColors.primary`.
- **Cuerpo central:**
  - Título / Número principal en negrita (`fontSize: 13.5 - 14`, `AppColors.textPrimary`), con `tabularFigures` si es numérico.
  - Subtítulo / Etiqueta descriptiva en gris secundario (`fontSize: 12`, `AppColors.textSecondary`, `FontWeight.w500`).
- **Pastillas de Acción a la derecha (`_buildBotonAccionFila`):**
  - Botones cuadrados de 28×28 px con `borderRadius: BorderRadius.circular(8)`.
  - **Editar:** Fondo `AppColors.primaryContainer.withValues(alpha: 0.45)` e ícono `Icons.edit_outlined` en `AppColors.primaryDark` (16 px).
  - **Eliminar:** Fondo `AppColors.moraLight` e ícono `Icons.delete_outline_rounded` en `AppColors.mora` (16 px).
  - Separación entre botones: `6 px`.

---

## 7. Botones Principales de Empty State

Cuando una vista no tiene datos y ofrece la acción principal de creación (ej. *«Registrar Primer Cliente»*):

```dart
Container(
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(14),
    boxShadow: [
      BoxShadow(
        color: AppColors.primary.withValues(alpha: 0.35),
        blurRadius: 10,
        offset: const Offset(0, 3),
      ),
    ],
  ),
  child: Material(
    color: AppColors.primary,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      onTap: onAccion,
      borderRadius: BorderRadius.circular(14),
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      splashColor: Colors.white24,
      highlightColor: Colors.white12,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: 13),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_add_alt_1_rounded, size: 20, color: Colors.white),
            SizedBox(width: 8),
            Text(
              'Registrar Primer Cliente',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    ),
  ),
)
```

---

## 8. Modales, Hojas Deslizantes y Botones Reactivos

### 8.1. Cabecera y Protección de Desbordamiento
- Manija superior centrada: `Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)))`.
- Icono temático circular (`padding: 8`, `primaryContainer`) + Título (16.5 px bold) + Subtítulo (12 px).
- **Protección de texto obligatoria:** El subtítulo DEBE tener `maxLines: 1` y `overflow: TextOverflow.ellipsis` para evitar *layout shift* en pantallas compactas o accesibilidad de fuentes grandes.
- Botón de reinicio: `Icons.restart_alt_rounded` en pastilla circular condicional (`if (!_esDefault)`), con un `const SizedBox(width: 8)` de respiro antes del botón para que el texto nunca choque con él.

### 8.2. Regla de Oro: Botón de Guardar / Aplicar Deshabilitado sin Cambios
En cualquier modal de edición o filtrado:
- Si el usuario **no modificó nada** respecto a los valores iniciales (`!_huboCambios`):
  - El botón primario DEBE estar deshabilitado: `color: AppColors.border.withValues(alpha: 0.65)` (o `0xFF859F91`), sin sombra (`boxShadow: null`), `onTap: null`, texto en `AppColors.textMuted` y leyenda contextual opcional como *«Sin cambios»*.
- En cuanto se modifique al menos un campo o criterio:
  - Se enciende en verde sólido `AppColors.primary`, habilita el tap y enciende su sombra difuminada `BoxShadow(color: AppColors.primary.withValues(alpha: 0.35), blurRadius: 10, offset: Offset(0, 3))`.

---

## 9. Paginación y Scroll Anchoring

- Tamaño de página estándar: **30 elementos** (`_tamanoPagina = 30`).
- Card inferior de navegación con botones circulares para página previa / siguiente, indicador textual *«Página X de Y»* y resumen de filas.
- **Scroll Anchoring:** Usar medición con `RenderBox` en `addPostFrameCallback` para compensar el offset del `ScrollController` tras el cambio de página, garantizando que el usuario mantenga el control en pantalla sin que la lista salte abruptamente hacia arriba.
- **Feedback de búsqueda / filtrado:** Usar esqueleto con animación shimmer fluida de 900 ms (`AnimationController` repetido en reversa) y transición suave de opacidad.

{
  fruits : [
    {name : "apple"},
    {physical : [
      {color}
    ]}
  ]
}
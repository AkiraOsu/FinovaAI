# Sistema de diseño

Modo claro basado en la propuesta Fusion. Modo oscuro basado en la propuesta Midnight. El código vive en `app/lib/design/`.

## Color

| Token | Claro (Fusion) | Oscuro (Midnight) | Uso |
|---|---|---|---|
| canvas | `#F3F4F7` | `#050507` | Fondo de pantalla |
| card | `#FFFFFF` | `#141418` | Tarjetas |
| cardAlt | `#F3F4F7` | `#1D1D23` | Fondos secundarios, teclas |
| hero | `#0B1220` | `#1D1D23` | Tarjeta principal del dashboard |
| text | `#0B1220` | `#F5F5F7` | Texto principal |
| muted | `#6B7280` | `#8B8B96` | Texto secundario |
| line | `#ECEEF2` | `#24242B` | Bordes y divisores |
| positive | `#12B886` | `#4ADE9B` | Dinero que entra, botón Cobrar |
| positiveSoft | `#DDF6EC` | `#12291F` | Fondos de éxito |
| warning | `#F59E0B` | `#F59E0B` | Pendiente y SIMULACIÓN |
| danger | `#E5484D` | `#FF6B6B` | Fallido |

Se leen con `context.finova.<token>`.

## Tipografía

Inter (Google Fonts).

| Estilo | Tamaño / peso | Uso |
|---|---|---|
| displayLarge | 44 / 800 | Monto en el teclado |
| displayMedium | 36 / 800 | Monto del dashboard y del pago exitoso |
| headlineMedium | 26 / 700 | Títulos de pantalla |
| titleMedium | 15 / 600 | Títulos de tarjeta |
| bodyLarge | 15 / 500 | Texto |
| labelSmall | 11 / 600 | Etiquetas y ejes |

Los montos usan cifras tabulares y centavos atenuados (`AmountText`).

## Espaciado, radios y movimiento

- Espaciado en múltiplos de 4: 4, 8, 12, 16, 20, 24, 32. Margen de página 20.
- Radios: 10, 14, 18 y 24 para tarjetas. Píldoras con radio completo.
- Elevación: sombra 1 en claro, sin sombra en oscuro.
- Animaciones de 160 y 280 ms.

## Componentes

`FinovaLogo`, `FCard`, `SimulationBanner`, `StatusChip`, `AmountText`, `InitialsAvatar`, `SectionTitle`, `EmptyState`, `ErrorView`, `LoadingBox`, `ChargeTile`, `MiniBars`, `BarSeriesChart`, `LineSeriesChart`.

## Logotipo

Marca cuadrada con tres barras ascendentes (la última en verde) y el texto "FINOVA AI" en Inter 800.

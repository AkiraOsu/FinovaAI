# Lista final de la entrega

**Cierre: martes 15 de diciembre de 2026, 23:59, hora de la Ciudad de México.** No hay entregas tardías. Se entrega en [pey.build](https://pey.build). Fuente: [reglas, secciones 5 y 10](https://hackatonmexico.com/reglas).

Estado revisado el 14 de diciembre de 2026.

## Lo que bloquea la entrega

Una entrega incompleta, o con la demo o el video sin funcionar, cuenta como no entregada.

| Listo | Qué falta | Quién |
|---|---|---|
| [x] | Pey activo con la cuenta de pruebas desde el 14 de diciembre, según [ACTIVAR_PEY.md](../ACTIVAR_PEY.md) | Dueño |
| [ ] | PENDIENTE: un cobro real de $0.01, pagado desde tu banco | Dueño |
| [x] | Demo web publicada en <https://finova-backend-ze05.onrender.com> | Equipo técnico |
| [ ] | PENDIENTE: crear la cuenta de prueba para el jurado en FINOVA, llenar los datos del negocio y dejar ahí el cobro real pagado | Dueño |
| [ ] | PENDIENTE: grabar y subir el video, según [guion-video.md](guion-video.md) | Dueño |
| [ ] | PENDIENTE: crear el proyecto en pey.build y vincular a todo el equipo | Dueño |

## Lo que pide el portal

| Listo | Elemento | Estado | Quién |
|---|---|---|---|
| [ ] | Nombre y descripción, máximo 500 palabras | Texto en [descripcion.md](descripcion.md). Falta quitar el aviso PENDIENTE. | Dueño |
| [ ] | Enlace público de la demo y acceso de prueba | Enlace listo. Falta la cuenta del jurado. | Dueño y equipo técnico |
| [ ] | Video de máximo 3 minutos | PENDIENTE | Dueño |
| [ ] | Declaración de componentes previos y de terceros | Borrador abajo. Falta confirmarlo. | Dueño |
| [ ] | Instrucciones, máximo 1,000 palabras | Texto en [instrucciones-de-prueba.md](instrucciones-de-prueba.md). Faltan acceso y contacto. | Dueño |
| [ ] | Lista de integrantes, igual a la del portal | PENDIENTE | Dueño |
| [ ] | Repositorio | Opcional | Dueño |

La contraseña de prueba se escribe solo en el portal. No la guardes en el repositorio.

## Lo que falta corregir en el producto

| Listo | Qué falta | Quién |
|---|---|---|
| [x] | `render.yaml` ya no regresa el servidor a simulación | Equipo técnico |
| [x] | Solo cobran de verdad los correos de `REAL_CHARGES_EMAILS`. La sección 7 prohíbe juntar pagos de terceros. | Equipo técnico |
| [x] | La app tiene aviso de privacidad. La sección 16 lo pide. | Equipo técnico |
| [ ] | PENDIENTE: nombre, correo y domicilio de la persona responsable en `app/lib/core/config/responsible.dart` | Dueño |

## Mensaje para Pey y los organizadores

Mándalo hoy. Las reglas dicen que la respuesta de legal@pey.mx obliga a los organizadores si preguntas antes del cierre (sección 7, "Zonas grises").

- Correo: legal@pey.mx, con copia a hola@aibuilders.lat y hola@mipey.mx
- WhatsApp: el botón de [hackatonmexico.com](https://hackatonmexico.com)
- También puedes usar la sección de preguntas de pey.build

> **Asunto: Hackatón México, CoDi aún no activo y cierre del 15 de diciembre**
>
> Hola. Participo con el proyecto FINOVA AI. Mi cuenta bancaria todavía no tiene CoDi activo en Pey.
>
> 1. ¿Pueden activarla antes del 15 de diciembre a las 23:59?
> 2. Mientras tanto usaré la cuenta de pruebas de su documentación. ¿Un cobro real de $0.01 a esa cuenta cumple las secciones 6 y 10 de las reglas?
> 3. Si la cuenta de pruebas falla, ¿hay una extensión o puedo entregar con otra evidencia?
> 4. En la demo, la cuenta del jurado cobraría a esa misma cuenta de pruebas. ¿Lo permiten?
>
> Correo de mi cuenta en Pey: [escribe tu correo]
>
> Gracias. [Tu nombre]

No incluyas la API key, el secreto del webhook ni contraseñas.

## Borrador de componentes

> El código de FINOVA AI se construyó durante el Periodo de Construcción. El primer registro del repositorio es del 7 de diciembre de 2026. [PENDIENTE: el dueño confirma si existían diseños, textos o código antes del 14 de noviembre y los enumera aquí.]
>
> Componentes de terceros: Flutter, Riverpod, GoRouter, fl_chart, qr_flutter, google_fonts y otros paquetes públicos de Flutter; Node.js, Fastify, Zod, jose, pg, PGlite y Standard Webhooks; PostgreSQL; Render; API de Pey; API de Claude, de Anthropic, opcional.

## Bounties de Shopify y WordPress

**FINOVA AI no cumple los requisitos de ninguno.** No inscribas el proyecto.

| Requisito | Shopify | WordPress | FINOVA AI |
|---|---|---|---|
| Producto | App de Shopify | Plugin de WordPress | App de Flutter |
| Infraestructura | Todo con AWS CDK | Todo con AWS CDK | Render |
| APIs | Lambda y API Gateway, en Python | Lambda y API Gateway, en Python | Node.js |
| Base de datos | DynamoDB, si guarda datos | DynamoDB, si guarda datos | PostgreSQL |

Cada bounty paga $60,000 MXN. Quien gana cede los derechos de ese desarrollo. Fuentes: [premios](https://pey.build/prizes) y [preguntas frecuentes](https://pey.build/faq).

FINOVA AI sí puede competir por los 100 lugares generales si la entrega está completa. No piden AWS.

## Cómo califica el jurado

| Criterio | Peso |
|---|---|
| Uso de CoDi y del API de Pey | 30% |
| Impacto y relevancia | 25% |
| Ejecución técnica | 15% |
| Experiencia y diseño | 15% |
| Originalidad | 15% |

Fuente: [reglas, sección 11](https://hackatonmexico.com/reglas).

## Última revisión, el 15 de diciembre

| Listo | Qué revisar | Quién |
|---|---|---|
| [ ] | `/v1/config` dice `"isSimulation":false` | Dueño |
| [ ] | La demo y el video abren en una ventana privada | Dueño |
| [ ] | La cuenta de prueba puede iniciar sesión | Dueño |
| [ ] | Ningún texto del portal dice PENDIENTE | Dueño |
| [ ] | Primera versión entregada antes de las 18:00. Se puede editar hasta las 23:59. | Dueño |

## Después del cierre

- No publiques cambios importantes hasta el 19 de diciembre, cuando salen los resultados.
- Responde rápido. El jurado puede pedir una demostración de hasta 20 minutos. Un enlace roto se corrige en 24 horas.
- Revisa en Render cuándo vence la base de datos. La gratuita dura [30 días desde su creación](https://render.com/docs/free). Las reglas recomiendan mantener la demo hasta el 31 de enero de 2027.

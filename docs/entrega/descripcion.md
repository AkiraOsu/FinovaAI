# FINOVA AI

**Cobra con CoDi, registra la venta y pregunta cómo va tu negocio.**

> PENDIENTE: el servidor cobra con CoDi real desde el 14 de diciembre, pero falta el primer cobro pagado. Entrega este texto y borra este aviso solo después del primer cobro real pagado.

## El problema

Un negocio pequeño cobra, anota la venta en otro lado y suma al final del día. Con transferencias, además, revisa su banco para saber si el pago llegó.

## Qué hace

FINOVA AI junta el cobro y el registro de ventas.

- **Cobrar.** El comerciante escribe un monto o una frase, como "Cobra 185 pesos por dos cafés y un sándwich". FINOVA prepara el cobro. El comerciante lo revisa y lo confirma.
- **Saber que pagaron.** La pantalla cambia a "Pago recibido" cuando Pey confirma el pago. La venta queda en el historial con su comprobante.
- **Entender las ventas.** Hay ingresos por día, horas pico, conceptos con más ingresos y metas de ventas.
- **Preguntar.** El asistente responde con los cobros registrados. Si no hay datos, lo dice. Nunca genera un cobro sin confirmación.

## Cómo usa el API de Pey

1. Al confirmar un cobro, el servidor llama `POST /codi/qr` con monto, concepto, referencia y una vigencia de 10 minutos.
2. La app muestra el QR CoDi que devuelve Pey.
3. El cliente lo escanea con la app de su banco y autoriza el pago.
4. Pey avisa con el webhook `codi.qr.payment_received`. El servidor verifica la firma antes de aceptarlo.
5. FINOVA registra la venta y la pantalla cambia.

Si el aviso no llega, el servidor consulta `GET /transaction/codi/qr/{id}` mientras el cobro está abierto.

La app no puede marcar un cobro como pagado. Solo lo hace el servidor con un pago confirmado por Pey. Un aviso repetido no duplica la venta. Un pago tardío, adicional o con otro monto queda señalado.

## Para quién es

Cafeterías, tiendas de abarrotes, panaderías, talleres y otros negocios pequeños de México. CoDi no cobra comisión por transacción y el dinero va directo a la cuenta bancaria ligada al cobro.

## Qué lo hace distinto

El cobro empieza con una frase normal y termina como dato útil. FINOVA lee el monto y el concepto. Si falta el precio, pregunta. Si la suma no coincide con el total, pide aclararlo.

## Tecnología

App en Flutter. Servidor en Node.js con Fastify y TypeScript. Base de datos PostgreSQL. Servidor y base de datos en Render. El asistente puede usar Claude. Sin esa conexión responde con reglas fijas sobre los mismos datos. Las llaves de Pey viven solo en el servidor.

## Límites actuales

- La demo usa una sola cuenta receptora de CoDi. Antes de abrirla a otros comercios, cada uno necesitará su propia cuenta.
- FINOVA registra cobros. No registra gastos, inventario ni facturas.

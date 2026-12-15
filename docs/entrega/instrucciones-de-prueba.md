# Cómo probar FINOVA AI

> PENDIENTE: el servidor cobra con CoDi real desde el 14 de diciembre, pero falta el primer cobro pagado. Entrega este texto y borra este aviso cuando cobre de verdad.

Tiempo: 5 minutos. Para pagar necesitas la app de un banco que acepte CoDi.

## Acceso

- **Demo web:** <https://finova-backend-ze05.onrender.com>
- **Correo:** `[PENDIENTE: correo de la cuenta de prueba]`
- **Contraseña:** `[PENDIENTE: se escribe solo en el portal pey.build]`

La primera carga puede tardar cerca de un minuto, porque el servidor se duerme cuando nadie lo usa. Si tarda más, recarga la página.

Usa la cuenta de prueba. No registres un negocio real ni datos de otras personas.

## Comprobar que los cobros son reales

Abre <https://finova-backend-ze05.onrender.com/v1/config>. Debe decir `"isSimulation":false`.

La app no debe mostrar la franja "SIMULACIÓN". Si aparece, el cobro no mueve dinero.

## Prueba 1. Cobro completo con CoDi

**Este pago usa dinero real y no se devuelve. Cobra solo $0.01.** El dinero llega a la cuenta de pruebas que Pey publica en su documentación. Tu banco mostrará a su titular como beneficiario.

1. Inicia sesión y toca **Cobrar**.
2. Escribe `0.01` y el concepto "Prueba jurado".
3. Toca **Continuar** y revisa el resumen. El método debe decir "CoDi vía Pey".
4. Toca **Confirmar y generar QR CoDi**.
5. Escanea el QR con la app de tu banco y autoriza el pago. Vence en 10 minutos.
6. Deja abierta la pantalla de FINOVA.

**Resultado esperado:** la pantalla cambia sola a "Pago recibido" y muestra el comprobante.

## Prueba 2. Cobro con una frase

1. Toca **Cobrar** y luego **Escribir**.
2. Escribe: `Cobra 185 pesos por dos cafés y un sándwich`.
3. Toca **Interpretar**.

**Resultado esperado:** aparece "Confirma el cobro" con $185.00 y el concepto "Dos cafés y un sándwich". Todavía no existe ningún cobro.

4. Toca **Editar** para salir sin generar el QR.

Prueba también `Cobra un café`. FINOVA debe preguntar el monto.

## Prueba 3. Cobro sin pagar

1. Genera otro cobro de $0.01 y no lo pagues.
2. Toca **Cancelar cobro** y confirma.

**Resultado esperado:** el cobro queda cancelado y no suma a las ventas.

Pey no publica una forma de anular un QR. Si alguien lo paga antes de que venza, FINOVA registra el pago y lo señala como "Pagado después de cancelar".

## Prueba 4. Ventas y metas

1. Abre **Actividad**. Ahí están los cobros con su estado.
2. Toca un cobro pagado para ver su comprobante.
3. Vuelve a **Inicio** y toca el ícono de estadísticas.
4. En **Inicio**, busca **Metas**, toca **Crear** o **Ver metas** y guarda una meta de ventas.

**Resultado esperado:** solo los pagos confirmados suman a las ventas y a la meta.

## Prueba 5. Asistente

Abre **Asistente** y escribe:

- `¿Cómo va mi negocio?`
- `¿Cuál fue mi mejor día este mes?`
- `Quiero vender $5,000 esta semana`

**Resultado esperado:** las respuestas usan los cobros de la cuenta. La última muestra una meta que debes confirmar.

Si dice "Asistente básico (sin IA)", está respondiendo con reglas fijas sobre los mismos datos.

## Si no puedes pagar con CoDi

Puedes hacer las pruebas 2 a 5 sin pagar. El video de la entrega muestra el cobro completo.

## Límites conocidos

- Todas las cuentas de la demo cobran a la misma cuenta bancaria.
- El correo para recuperar la contraseña no está conectado.
- FINOVA no verifica el RFC.

## Contacto

`[PENDIENTE: correo de la persona representante]`

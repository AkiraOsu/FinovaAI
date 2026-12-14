# Activar los cobros reales con Pey

Puedes hacer un cobro CoDi real hoy, aunque tu cuenta de banco todavía no esté activa en Pey. Pey publica una cuenta de pruebas que se activa de inmediato.

Guía escrita el 14 de diciembre de 2026 con la documentación pública de Pey. Dentro del portal de Pey puede haber pantallas que aquí no aparecen, porque la guía se escribió sin entrar a él.

## Antes de empezar

| Dato | Detalle | Fuente |
|---|---|---|
| Tu propia cuenta de banco | El registro con Banxico tarda 5 días hábiles. El portal del hackatón dice de 5 a 10. | [Pey](https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/), [preguntas frecuentes](https://pey.build/faq) |
| Cuenta de pruebas de Pey | Se activa de inmediato y recibe pagos reales. | [Pey](https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/) |
| Dinero enviado a la cuenta de pruebas | No se devuelve. Paga solo $0.01. | [Pey](https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/) |
| Costo de la API | Gratis durante el hackatón. | [Reglas, sección 8](https://hackatonmexico.com/reglas) |

Necesitas:

- una computadora con acceso a tu cuenta de Render;
- un teléfono con la app de tu banco, que pueda pagar con CoDi. Compruébalo antes de empezar;
- un lugar privado para copiar dos claves. Un administrador de contraseñas sirve.

**Las claves nunca van en un chat, en el repositorio ni en la app.** Solo van en Render, y las escribes tú.

## Parte 1. En Pey

1. Entra a [portal.pey.mx](https://portal.pey.mx) y crea tu perfil. Si ya lo tienes, inicia sesión.
2. Abre la sección **Finanzas**.
3. Crea una cuenta de pago de tipo **codi** con tu propia CLABE. Así empiezan a correr los 5 días hábiles. Si ya la registraste, sigue al paso 4.
4. Crea otra cuenta de pago de tipo **codi** con la cuenta de pruebas. La CLABE y el nombre están en [esta página de Pey](https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/), en "Comienza a probar de inmediato". Cópialos de ahí.
5. Abre la sección **Desarrollador**, en la barra lateral.
6. Haz clic en **Crear API Key** y ponle un nombre, por ejemplo "FINOVA pruebas".
7. Cuando te pida una cuenta de pago, elige la cuenta de pruebas.
8. Guarda la API key en tu lugar privado.
9. En la lista de API keys, haz clic en el **engrane** de la que acabas de crear.
10. Pega esta dirección y haz clic en **Crear Webhook**:

    ```
    https://finova-backend-ze05.onrender.com/v1/webhooks/pey
    ```

11. Guarda el secreto que aparece. Debe empezar con `whsec_`.

El webhook es el aviso que Pey manda a FINOVA cuando llega un pago. Fuentes: [crear la API key](https://docs.pey.mx/docs/tutorials/getting-started/create-an-api-key/) y [configurar el webhook](https://docs.pey.mx/docs/tutorials/getting-started/set-up-webhooks/).

## Parte 2. En Render

1. Entra a [dashboard.render.com](https://dashboard.render.com) y abre el servicio `finova-backend`.
2. Haz clic en **Environment**, en el panel izquierdo.
3. Si ves el botón **Edit**, haz clic en él.
4. Llena estas cuatro variables. Si alguna no existe, usa **Add variable**. No dejes espacios antes ni después del valor.

   | Nombre | Valor |
   |---|---|
   | `PEY_API_KEY` | la API key del paso 8 |
   | `PEY_WEBHOOK_SECRET` | el secreto del paso 11 |
   | `REAL_CHARGES_EMAILS` | los correos que pueden cobrar, separados por coma: el de tu cuenta de FINOVA y el de la cuenta del jurado |
   | `PAYMENTS_MODE` | `pey` |

5. Elige **Save and deploy** y espera a que termine.

Si falta una clave, el servidor nuevo no arranca y el registro dice "Configuración inválida". Render deja funcionando la versión anterior ([fuente](https://render.com/docs/deploys)).

Fuente de los botones de Render: [variables de entorno](https://render.com/docs/configure-environment-variables).

## Parte 3. Comprobar que ya es real

1. Abre <https://finova-backend-ze05.onrender.com/v1/config>. La primera vez puede tardar cerca de un minuto.
2. Busca esto:

   ```
   "paymentsMode":"pey","isSimulation":false,"paymentProvider":"Pey (CoDi)"
   ```

3. Si dice `"isSimulation":true`, sigue en simulación. Revisa `PAYMENTS_MODE` en Render.

Esta prueba confirma el modo. Solo un pago confirma que las claves son correctas.

## Parte 4. El primer cobro de $0.01

1. Abre FINOVA e inicia sesión. La franja "SIMULACIÓN" ya no debe aparecer. Si aparece, cierra y abre la app.
2. Toca **Cobrar**.
3. Escribe `0.01` y el concepto "Prueba".
4. Toca **Continuar**. El método debe decir "CoDi vía Pey".
5. Toca **Confirmar y generar QR CoDi**.
6. En tu teléfono, abre la app de tu banco y busca la opción de CoDi. El nombre cambia en cada banco.
7. Escanea el QR. Revisa que el monto sea $0.01 y que el beneficiario sea el de la cuenta de pruebas.
8. Autoriza el pago desde tu propia cuenta. El QR vence en 10 minutos.
9. FINOVA debe mostrar "Pago recibido".
10. En Pey, abre **Desarrollador**, el engrane de tu API key y **Webhook Logs**. Ahí se ve cada aviso y la respuesta de FINOVA ([fuente](https://docs.pey.mx/docs/webhooks/introduction/)).

El paso 10 importa. FINOVA también consulta a Pey cada 5 segundos mientras el QR está abierto. Por eso puede mostrar "Pago recibido" aunque el webhook esté mal.

## Si algo falla

| Qué ves | Qué hacer |
|---|---|
| "La cuenta CoDi no está activa en Pey" | Revisa que la API key esté ligada a la cuenta de pruebas. |
| "Pey respondió con un error (401)" | La API key está mal copiada. Pégala otra vez en Render. |
| Webhook Logs muestra respuesta 401 | El secreto está mal copiado. Pégalo otra vez en Render. |
| Webhook Logs muestra respuesta 404 | El servidor sigue en simulación. Repite la parte 3. |
| Tu banco no acepta $0.01 | Haz otro cobro de $1.00. Ese peso tampoco se devuelve. |
| "Tu negocio todavía no está habilitado para cobros reales" | Falta tu correo en `REAL_CHARGES_EMAILS`, o no es igual al de tu cuenta de FINOVA. |
| El QR venció | Toca **Nuevo cobro**. |

Contacto de Pey: [hola@mipey.mx o WhatsApp](https://pey.mx/contacto). No mandes tus claves a nadie.

## Dos cuidados con el modo real

**Revisa el modo después de cada actualización.** `render.yaml` ya no fija `PAYMENTS_MODE`, así que un despliegue respeta lo que pusiste en el panel. Aun así, repite la parte 3 después de cada actualización y antes de entregar.

**Todos los cobros reales llegan a una sola cuenta.** El servidor usa una sola API key. Por eso solo cobran los correos de `REAL_CHARGES_EMAILS`; pon ahí únicamente el tuyo y el del jurado. Las [reglas, sección 7](https://hackatonmexico.com/reglas), prohíben juntar pagos de terceros en una cuenta propia.

## Regresar a simulación

1. En Render, abre `finova-backend` y luego **Environment**.
2. Cambia `PAYMENTS_MODE` a `simulation`. Puedes dejar las otras dos variables.
3. Elige **Save and deploy**.
4. Abre [/v1/config](https://finova-backend-ze05.onrender.com/v1/config). Debe decir `"isSimulation":true`.

Hazlo cuando no haya cobros pendientes. En simulación, FINOVA no recibe avisos de Pey.

## Cuando se active tu propia cuenta

Si la registras el 14 de diciembre, 5 días hábiles se cumplen el 21 de diciembre. El concurso cierra el 15.

1. En Pey, crea otra API key ligada a tu cuenta.
2. Crea su webhook con la misma dirección. Cada API key tiene su propio secreto.
3. En Render, cambia `PEY_API_KEY` y `PEY_WEBHOOK_SECRET`.
4. Haz otro cobro de $0.01 y revisa que llegue a tu banco.

Espera a que se anuncien los resultados, el 19 de diciembre. Las reglas piden no hacer cambios importantes entre el cierre y los resultados.

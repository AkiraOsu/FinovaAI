{{flutter_js}}
{{flutter_build_config}}

const carga = document.getElementById('carga');

function mostrarError(error) {
  console.error(error);
  carga.classList.add('con-error');
  document.getElementById('carga-texto').textContent =
    'No se pudo abrir FINOVA AI. Revisa tu conexión y recarga la página.';
}

// Un archivo .js que no llega: los errores de <script> solo se ven en captura.
window.addEventListener(
  'error',
  (evento) => {
    if (evento.target instanceof HTMLScriptElement) mostrarError(evento.target.src);
  },
  true,
);

// La pantalla de carga de index.html se quita con el primer cuadro de la app.
window.addEventListener('flutter-first-frame', () => carga.remove(), { once: true });

_flutter.loader
  .load({
    onEntrypointLoaded: async (motor) => {
      try {
        const app = await motor.initializeEngine();
        await app.runApp();
      } catch (error) {
        mostrarError(error);
      }
    },
  })
  .catch(mostrarError);

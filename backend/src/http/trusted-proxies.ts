/**
 * Proxies que pueden escribir X-Forwarded-For delante del servicio: la red interna de Render y Cloudflare.
 * Con esta lista, `req.ip` es la última dirección que NO es de un proxy, es decir, la que se conectó a Cloudflare.
 * Con `trustProxy: true` bastaba mandar un X-Forwarded-For inventado para estrenar contador y saltarse los límites.
 *
 * Rangos de Cloudflare: https://www.cloudflare.com/ips/ (consultados el 14 de diciembre de 2026).
 */
export const TRUSTED_PROXIES = [
  "loopback",
  "linklocal",
  "uniquelocal",
  "100.64.0.0/10", // Red interna de nube (RFC 6598); ningún cliente llega de Internet con estas direcciones.
  "173.245.48.0/20",
  "103.21.244.0/22",
  "103.22.200.0/22",
  "103.31.4.0/22",
  "141.101.64.0/18",
  "108.162.192.0/18",
  "190.93.240.0/20",
  "188.114.96.0/20",
  "197.234.240.0/22",
  "198.41.128.0/17",
  "162.158.0.0/15",
  "104.16.0.0/13",
  "104.24.0.0/14",
  "172.64.0.0/13",
  "131.0.72.0/22",
  "2400:cb00::/32",
  "2606:4700::/32",
  "2803:f800::/32",
  "2405:b500::/32",
  "2405:8100::/32",
  "2a06:98c0::/29",
  "2c0f:f248::/32",
];

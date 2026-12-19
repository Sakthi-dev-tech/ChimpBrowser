// Shades a rounded graphite-glass pill using backdrop refraction, frost, and rim lighting.

precision mediump float;
/** @resolution */
uniform vec2 u_resolution;
/** @backdrop @mipmap */
uniform sampler2D u_backdrop;
/** @label Corner radius @default 32 @range 1, 48 */
uniform float u_radius;
/** @label Graphite density @default 0.82 @range 0, 1 */
uniform float u_density;
/** @label Refraction @default 7 @range 0, 16 */
uniform float u_refraction;
/** @label Frost @default 3 @range 0, 8 */
uniform float u_frost;
void main() {
  vec2 size = max(u_resolution, vec2(1.0));
  float radius = min(u_radius, min(size.x, size.y) * 0.5);
  vec2 p = gl_FragCoord.xy - size * 0.5;
  vec2 q = abs(p) - (size * 0.5 - radius);
  vec2 corner = max(q, 0.0);
  float distanceToEdge = -(length(corner) + min(max(q.x, q.y), 0.0) - radius);
  vec2 normal = length(corner) > 0.001 ? normalize(corner) * sign(p) : (q.x > q.y ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y)));
  float bevel = exp(-max(distanceToEdge, 0.0) / 5.0);
  vec2 uv = (gl_FragCoord.xy - normal * bevel * u_refraction) / size;
  vec2 frost = vec2(u_frost) / size;
  vec3 backdrop = texture2D(u_backdrop, uv).rgb * 0.4;
  backdrop += texture2D(u_backdrop, uv + vec2(frost.x, frost.y)).rgb * 0.15;
  backdrop += texture2D(u_backdrop, uv - vec2(frost.x, frost.y)).rgb * 0.15;
  backdrop += texture2D(u_backdrop, uv + vec2(frost.x, -frost.y)).rgb * 0.15;
  backdrop += texture2D(u_backdrop, uv + vec2(-frost.x, frost.y)).rgb * 0.15;
  vec3 color = mix(backdrop, vec3(0.075, 0.09, 0.115), u_density);
  float light = pow(max(dot(normal, normalize(vec2(-0.5, 0.85))), 0.0), 3.0);
  float rim = exp(-abs(distanceToEdge - 1.0) / 0.85);
  color += vec3(0.72, 0.83, 0.9) * (rim * (0.1 + light * 0.48) + bevel * light * 0.12);
  color -= bevel * (1.0 - light) * 0.035;
  gl_FragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}

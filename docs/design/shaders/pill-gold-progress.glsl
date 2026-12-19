// Renders a rounded gold progress bar with animated shimmer and a faint track.

precision mediump float;
/** @resolution */
uniform vec2 u_resolution;
/** @time */
uniform float u_time;
/** @label Loading progress @default 0.65 @range 0, 1 */
uniform float u_progress;
/** @label Shimmer speed (0 = still) @default 0.25 @range 0, 1 */
uniform float u_speed;
/** @label Gold @color @default #D9AC4E */
uniform vec3 u_gold;
void main() {
  vec2 size = max(u_resolution, vec2(1.0));
  float radius = size.y * 0.5;
  float progress = clamp(u_progress, 0.0, 1.0);
  float end = size.x * progress;
  float cap = min(radius, end * 0.5);
  vec2 p = gl_FragCoord.xy;
  vec2 nearest = vec2(clamp(p.x, cap, max(cap, end - cap)), radius);
  float coverage = (1.0 - smoothstep(cap - 0.65, cap + 0.65, length(p - nearest))) * step(0.0001, progress);
  vec2 trackPoint = vec2(clamp(p.x, radius, size.x - radius), radius);
  float track = 1.0 - smoothstep(radius - 0.65, radius + 0.65, length(p - trackPoint));
  float phase = fract(p.x / size.x - u_time * u_speed);
  float shine = exp(-pow((phase - 0.5) / 0.12, 2.0));
  vec3 gold = mix(u_gold, vec3(1.0, 0.91, 0.64), shine * 0.65);
  float alpha = max(coverage, track * 0.13);
  vec3 premultiplied = gold * coverage + u_gold * max(alpha - coverage, 0.0);
  gl_FragColor = vec4(premultiplied, alpha);
}

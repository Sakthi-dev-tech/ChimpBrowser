// Renders animated molten-gold folds with a left-to-right progress reveal.

#version 100
precision highp float;

/** @resolution */
uniform vec2 u_resolution;
/** @time */
uniform float u_time;
/**
 * @label Flow speed
 * @default 0.65
 * @range 0, 2
 */
uniform float u_speed;
/**
 * @label Progress
 * @default 1
 * @range 0, 1
 */
uniform float u_progress;

void main() {
    vec2 p = (gl_FragCoord.xy - 0.5 * u_resolution) / u_resolution.y;
    float t = u_time * u_speed;
    float bend = sin(p.x * 2.8 - t + sin(p.y * 5.0 + t) * 0.7);
    float wave = sin(p.x * 5.2 + p.y * 6.0 - t * 1.7 + bend * 2.4);
    float folds = 0.5 + 0.5 * sin(wave * 3.0 + p.x * 1.8 + p.y * 8.0 + t * 0.6);
    vec3 gold = mix(vec3(0.22, 0.085, 0.012), vec3(0.91, 0.56, 0.12), smoothstep(0.12, 0.65, folds));
    gold = mix(gold, vec3(1.0, 0.91, 0.58), smoothstep(0.70, 0.90, folds));
    gold = mix(gold, vec3(1.0, 0.98, 0.86), pow(folds, 22.0) * 0.85);
    float progress = clamp(u_progress, 0.0, 1.0);
    // Both rim edges advance together; 50% ends at the pill's horizontal midpoint.
    float remaining = progress * u_resolution.x - gl_FragCoord.x;
    float reveal = smoothstep(-0.6, 0.6, remaining);
    if (progress <= 0.0) reveal = 0.0;
    if (progress >= 1.0) reveal = 1.0;
    float tip = (1.0 - smoothstep(0.0, 9.0, abs(remaining))) * step(0.0001, progress) * (1.0 - step(1.0, progress));
    gold = mix(gold, vec3(1.0, 0.98, 0.86), tip);
    gl_FragColor = vec4(mix(vec3(0.24, 0.25, 0.23), gold, reveal), 1.0);
}

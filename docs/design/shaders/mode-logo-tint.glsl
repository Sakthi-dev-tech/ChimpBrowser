// Tints source content with the mode accent while preserving brightness and alpha.

precision mediump float;
/** @resolution */
uniform vec2 u_resolution;
/** @content */
uniform sampler2D u_content;
/** @label Mode accent @color @default #A6D9BE */
uniform vec3 u_accent;
void main() {
  vec4 source = texture2D(u_content, gl_FragCoord.xy / max(u_resolution, vec2(1.0)));
  float brightness = max(source.r, max(source.g, source.b));
  gl_FragColor = vec4(u_accent * brightness, source.a);
}

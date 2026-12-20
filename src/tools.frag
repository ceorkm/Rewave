// SPDX-License-Identifier: GPL-3.0-or-later
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;
    float corner;
};
layout(binding=1) uniform sampler2D source;
void main() {
    vec2 p = abs((qt_TexCoord0 - .5) * extent) - extent * .5 + corner;
    float edge = corner - length(max(p, vec2(0.0)));
    vec2 uv = mix(qt_TexCoord0, vec2(.5), .035 * exp(-abs(edge)*.35));
    vec2 stepUV = vec2(8.0) / max(extent, vec2(1.0));
    vec2 diag = stepUV * 1.35;
    vec3 color = texture(source, clamp(uv, 0.0, 1.0)).rgb * 0.20
               + (texture(source, clamp(uv + vec2(stepUV.x, 0.0), 0.0, 1.0)).rgb
                + texture(source, clamp(uv - vec2(stepUV.x, 0.0), 0.0, 1.0)).rgb
                + texture(source, clamp(uv + vec2(0.0, stepUV.y), 0.0, 1.0)).rgb
                + texture(source, clamp(uv - vec2(0.0, stepUV.y), 0.0, 1.0)).rgb) * 0.12
               + (texture(source, clamp(uv + diag, 0.0, 1.0)).rgb
                + texture(source, clamp(uv - diag, 0.0, 1.0)).rgb
                + texture(source, clamp(uv + vec2(diag.x, -diag.y), 0.0, 1.0)).rgb
                + texture(source, clamp(uv + vec2(-diag.x, diag.y), 0.0, 1.0)).rgb) * 0.08;
    vec3 panel = color * .31 + vec3(.033,.045,.072);
    fragColor = vec4(panel,1.0) * smoothstep(0.0, .8, edge) * qt_Opacity;
}

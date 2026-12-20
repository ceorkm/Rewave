// SPDX-License-Identifier: GPL-3.0-or-later
#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;
    float centerX;
};
layout(binding=1) uniform sampler2D source;

vec2 capsule(vec2 p, float run) {
    p.x -= clamp(p.x, -run, run);
    return p;
}

float glint(vec2 p, float d) {
    vec2 n = p / max(length(p), 0.001);
    float light = abs(dot(n, vec2(-0.52,-0.854)));
    return (0.09 + 0.44 * pow(light, 4.0)) * (1.0 - smoothstep(0.0, 1.15, abs(d - 0.5)));
}

void main() {
    vec2 xy = qt_TexCoord0 * extent;
    vec2 p = xy - extent * 0.5;
    vec2 outer = capsule(p, (extent.x - extent.y) * 0.5);
    vec2 lens = capsule(vec2(xy.x - centerX, p.y), 5.0);
    float rim = 20.0 - length(outer);
    float depth = 16.0 - length(lens);
    float inside = smoothstep(-0.35,0.35,depth);
    vec2 bend = outer * (0.29 * exp(-abs(rim) * 0.45))
              + lens * inside * (0.08 + 0.32 * exp(-abs(depth) * 0.36));
    vec2 uv = (xy + 8.0 - bend) / (extent + 16.0);
    vec2 stepUV = vec2(3.1) / (extent + 16.0);
    vec3 scene = texture(source, uv).rgb * 0.25;
    for (int i = 0; i < 4; ++i) {
        vec2 dir = vec2((i % 2 == 0) ? 1.0 : -1.0, (i < 2) ? 1.0 : -1.0);
        scene += 0.125 * texture(source, uv + stepUV * dir).rgb;
        scene += 0.0625 * texture(source, uv + stepUV * dir * 2.0).rgb;
    }
    float y = qt_TexCoord0.y;
    float luma = dot(scene, vec3(0.2126,0.7152,0.0722));
    vec3 color = scene * (0.47 / (1.0 + 1.3 * luma * luma)) + vec3(0.078,0.082,0.095);
    color += 0.12 * exp(-y * 6.0) + 0.055 * pow(y, 5.0);
    color += glint(outer, rim);
    color += inside * (0.145 + 0.155 * pow(2.0 * abs(y - 0.5), 2.0)
                      + 0.095 * exp(-abs(depth) * 0.4));
    color += glint(lens, depth) * 0.87;
    fragColor = vec4(color, 1.0) * smoothstep(0.0,0.8,rim) * qt_Opacity;
}

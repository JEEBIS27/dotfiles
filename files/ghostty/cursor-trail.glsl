// A brief trace on jumps helps locate the cursor without tracing typed text.
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = texture(iChannel0, fragCoord / iResolution.xy);
    vec2 size = max(iCurrentCursor.zw, vec2(1.0));
    vec2 current = iCurrentCursor.xy + vec2(size.x, -size.y) * 0.5;
    vec2 previous = iPreviousCursor.xy + vec2(iPreviousCursor.z, -iPreviousCursor.w) * 0.5;
    float age = max(0.0, iTime - iTimeCursorChange);
    const float duration = 0.16;
    vec2 delta = (current - previous) / size;
    float distanceCells = length(delta);
    if (iFocus <= 0 || age >= duration || distanceCells < 3.0) return;
    float remaining = 1.0 - age / duration;
    // Keep long jumps local to the destination, even across a full screen.
    vec2 tail = current - size * delta * min(1.0, 8.0 / distanceCells) * remaining * remaining;
    vec2 a = tail / size;
    vec2 b = current / size;
    vec2 point = fragCoord / size;
    vec2 segment = b - a;
    float t = clamp(dot(point - a, segment) / max(dot(segment, segment), 0.0001), 0.0, 1.0);
    float mask = 1.0 - smoothstep(0.3, 0.5, length(point - mix(a, b, t)));
    if (all(lessThan(abs(fragCoord - current), size * 0.5))) return;
    float alpha = 0.35 * remaining * t * mask;
    fragColor.rgb = mix(fragColor.rgb, iCurrentCursorColor.rgb, alpha);
}

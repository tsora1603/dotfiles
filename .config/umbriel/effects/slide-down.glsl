vec4 animation(vec2 uv) {
    // hidden: 1 = fully off, 0 = fully in place
    float hidden = umbriel_direction > 0.0
        ? 1.0 - umbriel_clamped_progress   // opening: drop in
        : umbriel_clamped_progress;        // closing: lift out
    vec2 src = vec2(uv.x, uv.y + hidden);  // flip to "uv.y - hidden" if it moves the wrong way
    if (src.y < 0.0 || src.y > 1.0) return vec4(0.0);
    return umbriel_sample(src);
}
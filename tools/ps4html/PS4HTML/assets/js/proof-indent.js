document.addEventListener('DOMContentLoaded', () => {
    document.querySelectorAll('.page-media-zoom-slider').forEach(input => {
        const media = input.closest('.page-media');
        const img = media?.querySelector('.page-media-stage img');
        updateMediaZoom(input);
        input.addEventListener('input', () => updateMediaZoom(input));
        img?.addEventListener('load', () => updateMediaZoom(input));
        window.addEventListener('resize', () => {
            if (Number(input.value) !== 100) updateMediaZoom(input);
        });
    });
});

function updateMediaZoom(input) {
    const media = input.closest('.page-media');
    const img = media?.querySelector('.page-media-stage img');
    if (!media || !img) return;

    const zoom = Number(input.value);
    const value = input.closest('.page-media-zoom-control')?.querySelector('.page-media-zoom-value');
    if (value) value.textContent = `${zoom}%`;

    if (zoom === 100) {
        img.style.width = '';
        img.style.maxWidth = '';
    } else {
        const stage = media.querySelector('.page-media-stage');
        const stageWidth = stage?.clientWidth || 0;
        let baseWidth = img.naturalWidth
            ? (stageWidth > 0 ? Math.min(img.naturalWidth, stageWidth) : img.naturalWidth)
            : 0;
        if (!baseWidth) {
            img.style.width = '';
            img.style.maxWidth = '';
            baseWidth = img.getBoundingClientRect().width || 0;
        }
        if (baseWidth > 0) {
            img.style.maxWidth = 'none';
            img.style.width = `${baseWidth * zoom / 100}px`;
        }
    }
    document.dispatchEvent(new Event('ps4html:layoutchange'));
}

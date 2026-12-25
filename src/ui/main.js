const address = document.querySelector('#address');
const mode = document.querySelector('#mode');
const lock = document.querySelector('#lock');

let currentURL = '';

function restore() {
  address.value = currentURL;
  address.setSelectionRange(0, 0);
  address.scrollLeft = 0;
  lock.toggleAttribute('hidden', !currentURL.startsWith('https://'));
}

window.updatePill = (url, state, focus) => {
  mode.textContent = mode.dataset.mode = state;
  currentURL = url;

  if (document.activeElement !== address) restore();
  if (focus) address.select();
};

address.addEventListener('blur', restore);
address.addEventListener('input', () => lock.toggleAttribute('hidden', true));

window.addEventListener('keydown', event => {
  if (event.isComposing) return;

  if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'l') {
    event.preventDefault();
    address.select();
  } else if (event.key === 'Enter' || event.key === 'Escape') {
    event.preventDefault();

    const text = event.key === 'Escape' ? '' : address.value.trim();
    if (!text && event.key === 'Enter') return;

    address.blur();
    window.chimpSubmit?.(text);
  }
});

// No argument signals readiness. The fallback keeps index.html previewable on disk.
if (window.chimpSubmit) window.chimpSubmit();
else window.updatePill('https://ziglang.org/documentation/0.16.0/#Slices', 'normal', false);

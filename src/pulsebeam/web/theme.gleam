// The inline bootstrap runs before paint. Only this exact script is allowed by
// the Content Security Policy; the HTTP smoke test checks the hash stays in sync.
pub const csp_directive =
  "; script-src 'sha256-6ou0hG5epqq5MmWJ9ZNvRCtURPk3O7Mh9CBuqZjaulQ='"

pub const head_script =
  "<script>(() => {
  const key = 'pulsebeam.theme';
  const root = document.documentElement;
  function apply(value) {
    if (value === 'dark' || value === 'light') root.dataset.theme = value;
    else delete root.dataset.theme;
  }
  try { apply(localStorage.getItem(key)); } catch {}
  document.addEventListener('DOMContentLoaded', () => {
    setupTheme();
    setupEditor();
  });
  function setupTheme() {
    const control = document.querySelector('#theme-control');
    control.value = root.dataset.theme || 'system';
    control.closest('.theme-picker').hidden = false;
    control.addEventListener('change', () => {
      apply(control.value);
      try {
        if (control.value === 'system') localStorage.removeItem(key);
        else localStorage.setItem(key, control.value);
      } catch {}
    });
  }
  function setupEditor() {
    const dialog = document.querySelector('[data-edit-dialog]');
    if (typeof dialog?.showModal !== 'function') return;
    const fallback = document.querySelector('[data-edit-fallback]');
    const trigger = document.querySelector('[data-edit-trigger]');
    const content = fallback.querySelector('[data-edit-content]');
    const cancel = content.querySelector('[data-edit-close]');
    dialog.append(content);
    fallback.hidden = true;
    trigger.hidden = false;
    cancel.hidden = false;
    trigger.addEventListener('click', () => dialog.showModal());
    cancel.addEventListener('click', () => dialog.close());
    dialog.addEventListener('close', () => {
      content.querySelector('form').reset();
      trigger.focus();
    });
    if (fallback.hasAttribute('data-edit-error')) dialog.showModal();
  }
})();</script>"

pub const control =
  "<div class='theme-picker' hidden><label for='theme-control'>Theme</label><select id='theme-control'><option value='system'>System</option><option value='light'>Light</option><option value='dark'>Dark</option></select></div>"

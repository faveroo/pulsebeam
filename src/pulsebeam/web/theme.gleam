// This inline script progressively enhances forms. Its exact bytes are allowed by
// the Content Security Policy; the HTTP smoke test checks the hash stays in sync.
pub const csp_directive =
  "; script-src 'sha256-QyH0FETiT5KEmBe3mIYfQT+gc977N1W1FRZuyLQjhcA='"

pub const head_script =
  "<script>(() => {
  document.addEventListener('DOMContentLoaded', () => {
    setupEditor();
    setupRequestForms();
  });
  function setupRequestForms() {
    document.querySelectorAll('select[name=request_method]').forEach(method => {
      const form = method.form;
      const payload = form.elements.request_payload;
      const contentType = form.elements.request_content_type;
      const confirmPost = form.elements.confirm_post;
      const expected = form.elements.expected_body;
      const validation = form.elements.expected_body_mode;
      const literalHelp = form.querySelector('[data-literal-help]');
      const jsonHelp = form.querySelector('[data-json-help]');
      function enable(field, enabled) {
        field.disabled = !enabled;
        field.closest('label').hidden = !enabled;
      }
      function update() {
        const post = method.value === 'POST';
        [payload, contentType, confirmPost].forEach(field => enable(field, post));
        confirmPost.required = post;
        const bodyAllowed = method.value !== 'HEAD';
        const json = validation.value === 'json_fields';
        enable(validation, bodyAllowed);
        enable(expected, bodyAllowed);
        expected.required = bodyAllowed && json;
        literalHelp.hidden = !bodyAllowed || json;
        jsonHelp.hidden = !bodyAllowed || !json;
      }
      method.addEventListener('change', update);
      validation.addEventListener('change', update);
      form.addEventListener('reset', () => requestAnimationFrame(update));
      update();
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

'use strict';

// Keep the current section visible in the horizontally scrolling mobile navigation.
const activeNav = document.querySelector('.navigation a.is-active');
if (activeNav && window.matchMedia('(max-width: 760px)').matches) {
  activeNav.scrollIntoView({ block: 'nearest', inline: 'center' });
}

// Confirm irreversible business actions before the browser submits the form.
document.addEventListener('submit', (event) => {
  const form = event.target;
  if (!(form instanceof HTMLFormElement)) return;
  const message = form.dataset.confirm;
  if (message && !window.confirm(message)) {
    event.preventDefault();
  }
});

// A required select with only a placeholder cannot produce a valid choice.
document.querySelectorAll('select[required]').forEach((select) => {
  if (Array.from(select.options).some((option) => option.value !== '')) return;
  const form = select.closest('form');
  if (!form) return;
  const submit = form.querySelector('button[type="submit"]');
  if (!submit) return;
  submit.disabled = true;
  submit.title = '必填项暂无可选项，请先检查相关业务数据。';
});

// A required checkbox group needs one selection, not every checkbox selected.
document.querySelectorAll('fieldset[data-required-group="true"]').forEach((group) => {
  const choices = Array.from(group.querySelectorAll('input[type="checkbox"]'));
  if (choices.length === 0) {
    const submit = group.closest('form').querySelector('button[type="submit"]');
    if (submit) {
      submit.disabled = true;
      submit.title = '必填项目暂无可选记录，请先检查相关业务数据。';
    }
    return;
  }
  const validate = () => {
    choices[0].setCustomValidity(choices.some((choice) => choice.checked) ? '' : '请至少选择一项。');
  };
  group.addEventListener('change', validate);
  window.addEventListener('pageshow', validate);
  validate();
});

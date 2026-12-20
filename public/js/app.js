/* Retainr Cohort Explorer — progressive enhancement only.
 *
 * No framework, no CDN. Every behaviour degrades gracefully when JavaScript is
 * disabled: forms still submit, links still navigate.
 */
(function () {
  'use strict';

  // Submit buttons show a busy label while their form posts, so a slow PBKDF2
  // login or a CSV import never looks like a dead button.
  function markBusy(form, submitter) {
    var button = submitter || form.querySelector('button[type="submit"]');
    if (!button) return;
    var label = button.getAttribute('data-busy-label');
    if (label) {
      button.textContent = label;
    }
    button.setAttribute('aria-busy', 'true');
    button.disabled = true;
  }

  document.addEventListener('submit', function (event) {
    var form = event.target;
    if (!(form instanceof HTMLFormElement)) return;

    if (form.hasAttribute('data-confirm')) {
      var message = form.getAttribute('data-confirm');
      if (message && !window.confirm(message)) {
        event.preventDefault();
        return;
      }
    }

    if (event.defaultPrevented) return;
    markBusy(form, event.submitter);
  });

  // "Go back" on the error screen — a real button, so it needs a handler.
  document.addEventListener('click', function (event) {
    var trigger = event.target.closest('[data-history-back]');
    if (!trigger) return;
    event.preventDefault();
    window.history.back();
  });

  // Keep the retention matrix scrolled to the newest week column on wide data.
  var scrollers = document.querySelectorAll('.card--matrix .table-scroll');
  scrollers.forEach(function (scroller) {
    if (scroller.scrollWidth > scroller.clientWidth) {
      scroller.scrollLeft = 0;
    }
  });
})();

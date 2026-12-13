/* Citation search controls. */
let citationRequest;

function do_citation() {
  const results = $('#cit-results');
  const input = $('#input-target');
  const perspective = $('#select-perspective').val();
  const group1 = $('#select-grouping-1').val();
  const group2 = $('#select-grouping-2').val();

  if (citationRequest) {
    citationRequest.abort();
  }
  results.text('Processing data, just a moment please.');
  citationRequest = $.ajax({
    url: 'citations/' + encodeURIComponent(perspective) + '/' + encodeURIComponent(group1),
    data: { item: input.data('citation-id') || input.val().trim(), group2: group2 },
    dataType: 'html',
    success: function (html) {
      results.html(html);
    },
    error: function (response, status) {
      if (status !== 'abort') {
        results.text('Could not load citations. Please try again.');
      }
    }
  });
}

function cit_set_value(perspective, item, label) {
  $('#select-perspective').val(perspective).trigger('change');
  $('#input-target').val(label || item).data('citation-id', item);
}

$(function () {
  const input = $('#input-target');
  const perspective = $('#select-perspective');

  input.autocomplete({
    appendTo: '#input-target-group',
    source: function (request, respond) {
      $.ajax({
        url: 'api/autocomplete',
        dataType: 'jsonp',
        data: { term: request.term, type: perspective.val() },
        success: respond,
        error: function () { respond([]); }
      });
    },
    select: function (event, ui) {
      input.val(ui.item.label).removeData('citation-id');
      return false;
    }
  });

  function updateAutocomplete() {
    input.autocomplete('close').autocomplete('option', 'disabled',
      !['concept', 'syn-func'].includes(perspective.val()));
  }

  perspective.on('change', function () {
    input.val('').removeData('citation-id');
    updateAutocomplete();
  });
  input.on('input', function () {
    input.removeData('citation-id');
  });
  input.on('keydown', function (event) {
    if (event.key === 'Enter' && !event.isDefaultPrevented()) {
      event.preventDefault();
      do_citation();
    }
  });

  $('#cit-results').on('click', '[data-citation-perspective]', function () {
    cit_set_value(this.dataset.citationPerspective, this.dataset.citationItem, this.dataset.citationLabel);
  }).on('click', '[data-citation-translation]', function () {
    show_dialog('att-tr-dialog', {
      line: this.dataset.line,
      seg_id: this.dataset.segmentId,
      att_id: this.dataset.citationTranslation
    });
  });

  updateAutocomplete();
  if (input.val().trim()) {
    do_citation();
  }
});

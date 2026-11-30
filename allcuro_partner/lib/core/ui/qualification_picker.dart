import 'package:flutter/material.dart';

import 'wizard_scaffold.dart';

/// Label of the free-text choice in every qualification picker.
const otherQualificationLabel = 'Other';

/// Qualification chips plus an "Other" chip that opens a text box, for when
/// the council register didn't give us one. Whatever is picked or typed is
/// checked by ALLCURO during review.
class QualificationPicker extends StatefulWidget {
  final String label;
  final List<String> options;

  /// Example shown in the "Other" text box.
  final String otherHint;

  /// Current value: one of [options], free text (shown under "Other"), or empty.
  final String value;
  final ValueChanged<String> onChanged;

  const QualificationPicker({
    super.key,
    this.label = 'Qualification',
    required this.options,
    this.otherHint = 'As on your certificate',
    required this.value,
    required this.onChanged,
  });

  @override
  State<QualificationPicker> createState() => _QualificationPickerState();
}

class _QualificationPickerState extends State<QualificationPicker> {
  late bool _other;
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    _other = widget.value.trim().isNotEmpty && !widget.options.contains(widget.value);
    _text = TextEditingController(text: _other ? widget.value : '');
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _pick(String option) {
    setState(() => _other = false);
    widget.onChanged(option);
  }

  void _pickOther() {
    setState(() => _other = true);
    widget.onChanged(_text.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WizardSectionLabel(widget.label),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in widget.options)
              WizardChoiceChip(label: o, selected: !_other && widget.value == o, onTap: () => _pick(o)),
            WizardChoiceChip(label: otherQualificationLabel, selected: _other, onTap: _pickOther),
          ],
        ),
        if (_other) ...[
          const SizedBox(height: 12),
          WizardTextField(
            key: const ValueKey('qualification-other'),
            controller: _text,
            label: 'Your qualification',
            hint: widget.otherHint,
            onChanged: (v) => widget.onChanged(v.trim()),
          ),
        ],
      ],
    );
  }
}

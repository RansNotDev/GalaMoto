import 'package:material_ui/material_ui.dart';

class BikeDialog extends StatefulWidget {
  final String brand, model;
  final bool online;
  const BikeDialog({
    super.key,
    this.brand = '',
    this.model = '',
    required this.online,
  });
  @override
  State<BikeDialog> createState() => _BikeDialogState();
}

class _BikeDialogState extends State<BikeDialog> {
  final form = GlobalKey<FormState>();
  late final brand = TextEditingController(text: widget.brand);
  late final model = TextEditingController(text: widget.model);
  @override
  void dispose() {
    brand.dispose();
    model.dispose();
    super.dispose();
  }

  void submit() {
    if (form.currentState!.validate()) {
      Navigator.pop(context, (
        brand: brand.text.trim(),
        model: model.text.trim(),
      ));
    }
  }

  Widget input(
    String label,
    String hint,
    TextEditingController controller,
    bool last,
  ) {
    return TextFormField(
      controller: controller,
      autofocus: !last,
      maxLength: 50,
      textCapitalization: TextCapitalization.words,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => submit() : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
      ),
      validator: (v) => v == null || v.trim().isEmpty
          ? 'Enter the ${label.toLowerCase()}'
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.model.isEmpty ? 'Add motorcycle' : 'Edit motorcycle'),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            input('Brand', 'Honda', brand, false),
            const SizedBox(height: 18),
            input('Model', 'Winner X', model, true),
            const SizedBox(height: 14),
            Text(
              widget.online
                  ? 'GalaMoto checks saved specs first, then searches Wikipedia by brand and model if needed.'
                  : 'Offline lookup only. You can retry online from Garage.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: submit, child: const Text('Save')),
    ],
  );
}

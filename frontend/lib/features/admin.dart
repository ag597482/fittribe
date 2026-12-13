import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';

import '../core/state.dart';
import '../core/ui.dart';

Widget? adminScreen(HealthState s) => switch (s.route) {
  'admin-catalog' => _Catalog(s),
  'admin-editor' => _Editor(s, key: ValueKey(s.selectedAdminId)),
  'admin-publish' => _Publish(s),
  'admin-image' => _ImageForm(s),
  'admin-image-review' => _ImageReview(s),
  'admin-jobs' => _Jobs(s),
  'admin-users' => _Users(s),
  'admin-reports' => _Reports(s),
  _ => null,
};
Widget _shell(
  HealthState s,
  String title,
  Widget body, {
  String section = 'Exercises',
  bool back = false,
}) => HealthShell(
  state: s,
  title: title,
  section: section,
  admin: true,
  showBack: back,
  child: body,
);

class _Catalog extends StatefulWidget {
  const _Catalog(this.s);
  final HealthState s;
  @override
  State<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<_Catalog> {
  String search = '', filter = 'All';
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final rows = s.catalogExercises
        .where(
          (e) =>
              e.name.toLowerCase().contains(search.toLowerCase()) &&
              (filter == 'All' || e.status == filter),
        )
        .toList();
    return _shell(
      s,
      'Exercise catalog',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'Exercise catalog',
            eyebrow: 'Content studio',
            subtitle: 'Thoughtful guidance for every kind of movement.',
          ),
          Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 180,
              child: ActionButton(
                'New exercise',
                icon: Icons.add,
                onPressed: () {
                  final e = AdminExercise(
                    'a${DateTime.now().microsecondsSinceEpoch}',
                    '',
                  );
                  s.adminExercises.add(e);
                  s.selectedAdminId = e.id;
                  s.go('admin-editor');
                },
              ),
            ),
          ),
          Panel(
            child: Column(
              children: gap([
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search exercises',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() => search = v),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in ['All', 'Draft', 'Published', 'Archived'])
                      ChoiceChip(
                        label: Text(f),
                        selected: filter == f,
                        onSelected: (_) => setState(() => filter = f),
                      ),
                  ],
                ),
              ]),
            ),
          ),
          Panel(
            padding: 12,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 30,
                headingTextStyle: const TextStyle(
                  fontSize: 11,
                  color: H.muted,
                  fontWeight: FontWeight.w700,
                ),
                columns: [
                  for (final label in [
                    'Exercise',
                    'Equipment',
                    'Difficulty',
                    'Status',
                    'Updated · IST',
                    'Actions',
                  ])
                    DataColumn(label: Text(label)),
                ],
                rows: rows
                    .map(
                      (e) => DataRow(
                        cells: [
                          DataCell(
                            Text(
                              e.name.isEmpty ? 'Untitled exercise' : e.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DataCell(Text(e.equipment)),
                          DataCell(Text(e.difficulty)),
                          DataCell(
                            Badge(
                              s.adminDrafts.containsKey(e.id)
                                  ? '${e.status} · draft changes'
                                  : e.status,
                              color: e.status == 'Draft' ? H.apricot : H.green,
                            ),
                          ),
                          const DataCell(Text('6 Nov 2026')),
                          DataCell(
                            Row(
                              children: [
                                TextButton(
                                  onPressed: () {
                                    s.selectedAdminId = e.id;
                                    s.go('admin-editor');
                                  },
                                  child: const Text('Edit'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    s.selectedAdminId = e.id;
                                    s.go('admin-publish');
                                  },
                                  child: const Text('Preview'),
                                ),
                                IconButton(
                                  tooltip: e.status == 'Archived'
                                      ? 'Restore as draft'
                                      : 'Archive',
                                  onPressed: () async {
                                    if (await confirm(
                                      context,
                                      e.status == 'Archived'
                                          ? 'Restore exercise?'
                                          : 'Archive exercise?',
                                      e.status == 'Archived'
                                          ? 'Restore this item as an unpublished draft.'
                                          : 'This item will be removed from the active catalog.',
                                      action: e.status == 'Archived'
                                          ? 'Restore'
                                          : 'Archive',
                                    )) {
                                      e.status = e.status == 'Archived'
                                          ? 'Draft'
                                          : 'Archived';
                                      s.changed();
                                    }
                                  },
                                  icon: Icon(
                                    e.status == 'Archived'
                                        ? Icons.restore
                                        : Icons.archive_outlined,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
          if (rows.isEmpty) const Note('No exercises match these filters.'),
          const Note(
            'Local content preview. Publishing here updates this sample catalog; server publication will be connected later.',
          ),
        ]),
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  const _Editor(this.s, {super.key});
  final HealthState s;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  late TextEditingController name, instructions, muscle;
  late String equipment, difficulty, tracking;
  late bool image;
  Uint8List? imageBytes;
  @override
  void initState() {
    super.initState();
    final e = widget.s.selectedAdminExercise;
    name = TextEditingController(text: e.name);
    instructions = TextEditingController(text: e.instructions);
    muscle = TextEditingController(text: e.muscle);
    equipment = e.equipment;
    difficulty = e.difficulty;
    tracking = e.tracking;
    image = e.approvedImage;
    imageBytes = e.imageBytes;
  }

  @override
  void dispose() {
    name.dispose();
    instructions.dispose();
    muscle.dispose();
    super.dispose();
  }

  bool save() {
    if (!form.currentState!.validate()) return false;
    final e = widget.s.selectedAdminExercise.copy();
    e.name = name.text.trim();
    e.instructions = instructions.text.trim();
    e.muscle = muscle.text.trim();
    e.equipment = equipment;
    e.difficulty = difficulty;
    e.tracking = tracking;
    e.approvedImage = image;
    e.imageBytes = imageBytes;
    widget.s.saveAdminDraft(e);
    return true;
  }

  Widget select(
    String title,
    String value,
    List<String> values,
    ValueChanged<String> onChange,
  ) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: title),
    items: values
        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
        .toList(),
    onChanged: (v) => setState(() => onChange(v!)),
  );
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return _shell(
      s,
      'Exercise editor',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'Shape a better movement',
            eyebrow: 'Exercise editor',
            subtitle: 'Clear instructions. Consistent imagery. Intentional publishing.',
          ),
          const Note(
            'Changes remain in draft until published. Publishing is a separate review step.',
          ),
          Form(
            key: form,
            child: AdaptiveColumns(
              main: Panel(
                child: Column(
                  children: gap([
                    Field(
                      'Exercise name',
                      controller: name,
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'Enter a name' : null,
                    ),
                    Field(
                      'Instructions · one step per line',
                      controller: instructions,
                      maxLines: 5,
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Add exercise instructions'
                          : null,
                    ),
                    Field(
                      'Muscle groups',
                      controller: muscle,
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Add a muscle group'
                          : null,
                    ),
                    select('Equipment', equipment, [
                      'Dumbbells',
                      'Bodyweight',
                      'Mat',
                    ], (v) => equipment = v),
                    select('Difficulty', difficulty, [
                      'Beginner',
                      'Intermediate',
                      'Advanced',
                    ], (v) => difficulty = v),
                    select('Tracking type', tracking, [
                      'Load and reps',
                      'Reps',
                      'Duration',
                    ], (v) => tracking = v),
                  ]),
                ),
              ),
              side: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: gap([
                    const Heading('Exercise imagery', size: 21),
                    if (imageBytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(
                          imageBytes!,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.contain,
                        ),
                      )
                    else if (s.selectedAdminExercise.imageAsset != null)
                      _stitchImage(
                        s.selectedAdminExercise.imageAsset!,
                        height: 180,
                        fit: BoxFit.contain,
                      )
                    else
                      ExerciseArt(
                        s.selectedAdminExercise.artworkId,
                        height: 180,
                      ),
                    Badge(
                      image ? 'Approved for draft' : 'Image needed',
                      color: image ? H.green : H.apricot,
                    ),
                    ActionButton(
                      'Upload image',
                      secondary: true,
                      icon: Icons.upload_outlined,
                      onPressed: () async {
                        try {
                          final file = await FilePicker.pickFile(
                            type: FileType.custom,
                            allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
                          );
                          if (file == null) return;
                          if ((await file.length() ?? 0) > 8 * 1024 * 1024) {
                            if (context.mounted) {
                              toast(
                                context,
                                'Choose an image smaller than 8 MB.',
                              );
                            }
                            return;
                          }
                          final bytes = await file.readAsBytes();
                          if (bytes.length > 8 * 1024 * 1024) {
                            if (context.mounted) {
                              toast(
                                context,
                                'Choose an image smaller than 8 MB.',
                              );
                            }
                            return;
                          }
                          final codec = await ui.instantiateImageCodec(
                            bytes,
                            targetWidth: 1200,
                          );
                          codec.dispose();
                          if (!mounted) return;
                          setState(() {
                            imageBytes = bytes;
                            image = false;
                          });
                          if (context.mounted) {
                            toast(
                              context,
                              'Image loaded locally. Review and approve it for this draft.',
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            toast(
                              context,
                              'Could not open this image. Choose a PNG, JPG or WebP file.',
                            );
                          }
                        }
                      },
                    ),
                    if (imageBytes != null && !image)
                      ActionButton(
                        'Approve uploaded image',
                        secondary: true,
                        onPressed: () => setState(() => image = true),
                      ),
                    ActionButton(
                      'Generate image',
                      secondary: true,
                      icon: Icons.auto_awesome_outlined,
                      onPressed: () {
                        if (save()) s.go('admin-image');
                      },
                    ),
                    const Text(
                      'Review pose and anatomy before approval.',
                      style: TextStyle(fontSize: 12, color: H.muted),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 150,
                child: ActionButton(
                  'Save draft',
                  secondary: true,
                  onPressed: () {
                    if (save()) {
                      toast(context, 'Draft saved in this local preview.');
                    }
                  },
                ),
              ),
              SizedBox(
                width: 150,
                child: ActionButton(
                  'Preview',
                  secondary: true,
                  onPressed: () {
                    if (save()) s.go('admin-publish');
                  },
                ),
              ),
              SizedBox(
                width: 180,
                child: ActionButton(
                  'Publish',
                  onPressed: () {
                    if (save()) s.go('admin-publish');
                  },
                ),
              ),
            ],
          ),
        ]),
      ),
      back: true,
    );
  }
}

class _Publish extends StatelessWidget {
  const _Publish(this.s);
  final HealthState s;
  @override
  Widget build(BuildContext context) {
    final e = s.selectedAdminExercise;
    final ready =
        e.name.trim().isNotEmpty &&
        e.instructions.trim().isNotEmpty &&
        e.muscle.trim().isNotEmpty &&
        e.approvedImage;
    return _shell(
      s,
      'Publish review',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'A final, thoughtful check',
            eyebrow: 'Publish review',
            subtitle: 'Review exactly what you are about to make available.',
          ),
          AdaptiveColumns(
            main: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  if (e.imageBytes != null)
                    Image.memory(
                      e.imageBytes!,
                      height: 250,
                      width: double.infinity,
                      fit: BoxFit.contain,
                    )
                  else if (e.imageAsset != null)
                    _stitchImage(
                      e.imageAsset!,
                      height: 250,
                      fit: BoxFit.contain,
                    )
                  else
                    ExerciseArt(e.artworkId, height: 250),
                  Heading(
                    e.name.isEmpty ? 'Untitled exercise' : e.name,
                    size: 26,
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Badge(e.equipment),
                      Badge(e.difficulty),
                      Badge(e.muscle),
                    ],
                  ),
                  Text('Tracking: ${e.tracking}'),
                  for (var i = 0; i < e.instructions.split('\n').length; i++)
                    Text('${i + 1}. ${e.instructions.split('\n')[i]}'),
                ]),
              ),
            ),
            side: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  const Heading('Ready to publish?', size: 21),
                  for (final entry in {
                    'Exercise name': e.name.trim().isNotEmpty,
                    'Instructions': e.instructions.trim().isNotEmpty,
                    'Classification': e.muscle.trim().isNotEmpty,
                    'Approved image': e.approvedImage,
                  }.entries)
                    Row(
                      children: [
                        Icon(
                          entry.value
                              ? Icons.check_circle_outline
                              : Icons.radio_button_unchecked,
                          color: entry.value ? H.green : H.apricot,
                          size: 20,
                        ),
                        const SizedBox(width: 9),
                        Expanded(child: Text(entry.key)),
                      ],
                    ),
                  ActionButton(
                    e.status == 'Published' ? 'Published' : 'Publish exercise',
                    onPressed: !ready || e.status == 'Published'
                        ? null
                        : () {
                            s.publishAdminDraft();
                            toast(
                              context,
                              'Exercise published in the sample admin catalog.',
                            );
                          },
                  ),
                  ActionButton(
                    'Back to editing',
                    secondary: true,
                    onPressed: () => s.go('admin-editor'),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
      back: true,
    );
  }
}

Widget _stitchImage(
  String asset, {
  double height = 220,
  BoxFit fit = BoxFit.cover,
}) => ClipRRect(
  borderRadius: BorderRadius.circular(12),
  child: Image.asset(asset, width: double.infinity, height: height, fit: fit),
);
Widget _adminSplit(
  Widget left,
  Widget right, {
  int leftFlex = 5,
  int rightFlex = 7,
}) => LayoutBuilder(
  builder: (context, c) => c.maxWidth > 760
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: leftFlex, child: left),
            const SizedBox(width: 24),
            Expanded(flex: rightFlex, child: right),
          ],
        )
      : Column(children: gap([left, right], space: 24)),
);
Widget _mintTile(String label, String value, {IconData? icon}) => Container(
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: H.mint,
    borderRadius: BorderRadius.circular(12),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (icon != null) ...[Icon(icon, size: 20), const SizedBox(height: 8)],
      Text(label, style: const TextStyle(fontSize: 10, color: H.muted)),
      const SizedBox(height: 5),
      Text(
        value,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ],
  ),
);
Widget _tiles(List<Widget> children, {int columns = 2}) => LayoutBuilder(
  builder: (context, c) {
    final cols = c.maxWidth < 340 ? 1 : columns;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final child in children)
          SizedBox(width: (c.maxWidth - (cols - 1) * 10) / cols, child: child),
      ],
    );
  },
);
const _standardImagePrompt =
    'Clear fitness illustration on a neutral warm cream background. An Indian adult demonstrates a seated dumbbell shoulder press. Show the complete posture, dumbbells, hands and bench clearly, with calm sage and forest green accents.';

class _ImageForm extends StatefulWidget {
  const _ImageForm(this.s);
  final HealthState s;
  @override
  State<_ImageForm> createState() => _ImageFormState();
}

class _ImageFormState extends State<_ImageForm> {
  final prompt = TextEditingController(text: _standardImagePrompt);
  int style = 0;
  bool landscape = true;
  final styles = [
    'Clear fitness illustration',
    'Movement diagram',
    'Minimalist line art',
    'Studio fitness photo',
  ];
  final descriptions = [
    'Neutral cream background, soft organic palette, clear movement detail.',
    'Visible movement direction and posture reference points.',
    'Clean contours, clear checkpoints and minimal texture.',
    'Warm diffuse lighting, muted activewear and a simple setting.',
  ];
  @override
  void dispose() {
    prompt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final e = s.selectedAdminExercise;
    return _shell(
      s,
      'Image generation',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Text(
            'Exercises  /  Exercise draft  /  Generate visual asset',
            style: TextStyle(fontSize: 11, color: H.muted),
          ),
          Wrap(
            spacing: 18,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Heading('Anatomical Illustration Generator', size: 30),
              const Badge('DRAFT'),
              SizedBox(
                width: 260,
                child: Panel(
                  padding: 15,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Preview generation allowance      ${s.jobs.length} / 20',
                        style: const TextStyle(fontSize: 11),
                      ),
                      const SizedBox(height: 9),
                      LinearProgressIndicator(
                        value: (s.jobs.length / 20).clamp(0, 1),
                        backgroundColor: H.mint,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Sample jobs · No paid usage',
                        style: TextStyle(fontSize: 10, color: H.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          _adminSplit(
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  Row(
                    children: [
                      const Icon(Icons.circle, size: 9, color: H.apricot),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Text(
                          'Target Exercise Spec',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        e.id.toUpperCase(),
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                  const Divider(),
                  const Text(
                    'MOVEMENT NAME',
                    style: TextStyle(fontSize: 10, letterSpacing: .6),
                  ),
                  Heading(e.name, size: 24),
                  Badge('${e.equipment} · ${e.muscle}'),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: H.mint,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Reference Style Blueprint',
                          style: TextStyle(fontSize: 11),
                        ),
                        const SizedBox(height: 12),
                        _stitchImage(
                          'assets/stitch_images/55a802253096a7ee.png',
                          height: 245,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Warm neutral background, clear pose and consistent visual detail.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Text(
                    'MOVEMENT CONTEXT',
                    style: TextStyle(fontSize: 10, letterSpacing: .7),
                  ),
                  _tiles([
                    _mintTile('Target muscles', e.muscle),
                    _mintTile('Equipment', e.equipment),
                    _mintTile('Difficulty', e.difficulty),
                    _mintTile('Tracked metrics', e.tracking),
                  ]),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCFEEE3),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Exercise reference checklist',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        for (final line in e.instructions.split('\n'))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '• $line',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Note(
                    'Current asset status: Draft. Generated artwork must be reviewed before it is attached.',
                  ),
                ]),
              ),
            ),
            Column(
              children: gap([
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: gap([
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Expanded(
                            child: Heading(
                              'Master Prompt Synthesis',
                              eyebrow: 'Image description',
                              size: 25,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Reset to standard',
                            onPressed: () => setState(
                              () => prompt.text = _standardImagePrompt,
                            ),
                            icon: const Icon(Icons.restart_alt),
                          ),
                        ],
                      ),
                      Field(
                        'Visual description & pose details',
                        controller: prompt,
                        maxLines: 7,
                        onChanged: (_) => setState(() {}),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${prompt.text.length} characters',
                          style: const TextStyle(fontSize: 10, color: H.muted),
                        ),
                      ),
                      const Text(
                        'Append visual details:',
                        style: TextStyle(fontSize: 12),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final token in [
                            'Full body in frame',
                            'Seated bench posture',
                            'Clear hands and equipment',
                            'Neutral background',
                          ])
                            ActionChip(
                              label: Text(
                                '+ $token',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onPressed: () => setState(
                                () => prompt.text = '${prompt.text} $token.',
                              ),
                            ),
                        ],
                      ),
                      const Text(
                        'Visual Render Style',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      LayoutBuilder(
                        builder: (context, c) => Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (var i = 0; i < styles.length; i++)
                              SizedBox(
                                width: c.maxWidth > 390
                                    ? (c.maxWidth - 10) / 2
                                    : c.maxWidth,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setState(() => style = i),
                                  child: Container(
                                    padding: const EdgeInsets.all(15),
                                    decoration: BoxDecoration(
                                      color: style == i ? H.green : H.mint,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(
                                              style == i
                                                  ? Icons.radio_button_checked
                                                  : Icons.radio_button_off,
                                              size: 18,
                                              color: style == i
                                                  ? Colors.white
                                                  : H.ink,
                                            ),
                                            const SizedBox(width: 9),
                                            Expanded(
                                              child: Text(
                                                styles[i],
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: style == i
                                                      ? Colors.white
                                                      : H.ink,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 7),
                                        Text(
                                          descriptions[i],
                                          style: TextStyle(
                                            fontSize: 11,
                                            height: 1.5,
                                            color: style == i
                                                ? H.mint
                                                : H.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Text(
                        'Aspect ratio template',
                        style: TextStyle(fontSize: 12),
                      ),
                      Wrap(
                        spacing: 10,
                        children: [
                          ChoiceChip(
                            label: const Text('16:9 Landscape'),
                            selected: landscape,
                            onSelected: (_) => setState(() => landscape = true),
                          ),
                          ChoiceChip(
                            label: const Text('1:1 Square'),
                            selected: !landscape,
                            onSelected: (_) =>
                                setState(() => landscape = false),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2F3ED),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '☑  Editorial Workflow Note',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            SizedBox(height: 10),
                            Text(
                              'Generated assets enter candidate review before joining an exercise draft. Review exercise pose and anatomy before approval. Publish the exercise separately.',
                              style: TextStyle(height: 1.7),
                            ),
                          ],
                        ),
                      ),
                      const Note(
                        'Local simulation: Generate image shows bundled Stitch sample artwork. No AI service is connected.',
                        icon: Icons.science_outlined,
                      ),
                      const Divider(),
                      ActionButton(
                        'Generate image',
                        icon: Icons.auto_awesome_outlined,
                        onPressed: s.jobs.length >= 20
                            ? null
                            : () {
                                if (prompt.text.trim().isEmpty) {
                                  toast(context, 'Add an image description.');
                                  return;
                                }
                                final job = ImageJob(
                                  'j${DateTime.now().microsecondsSinceEpoch}',
                                  e.name,
                                  'Ready for review',
                                  exerciseId: e.id,
                                  artworkId: e.artworkId,
                                  prompt: prompt.text.trim(),
                                  style: styles[style],
                                  aspectRatio: landscape
                                      ? '16:9 Landscape'
                                      : '1:1 Square',
                                  imageAsset: e.artworkId == 'press'
                                      ? 'assets/stitch_images/de58342e48d7fe79.png'
                                      : null,
                                );
                                s.jobs.add(job);
                                s.selectedJobId = job.id;
                                s.go('admin-image-review');
                              },
                      ),
                      ActionButton(
                        'Back to exercise draft',
                        secondary: true,
                        icon: Icons.arrow_back,
                        onPressed: () => s.go('admin-editor'),
                      ),
                    ]),
                  ),
                ),
                _tiles([
                  Panel(
                    padding: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.palette_outlined, size: 20),
                        const SizedBox(height: 10),
                        const Text(
                          'Calm visual language',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Neutral backgrounds and consistent, readable illustrations.',
                          style: TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Panel(
                    padding: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.verified_user_outlined, size: 20),
                        const SizedBox(height: 10),
                        const Text(
                          'Review before release',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'An image joins a draft only after administrator approval.',
                          style: TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ]),
              ], space: 22),
            ),
          ),
        ], space: 24),
      ),
      section: 'Image jobs',
      back: true,
    );
  }
}

class _ImageReview extends StatefulWidget {
  const _ImageReview(this.s);
  final HealthState s;
  @override
  State<_ImageReview> createState() => _ImageReviewState();
}

class _ImageReviewState extends State<_ImageReview> {
  bool grid = false;
  final checks = [true, true, true, true];
  Widget candidate(ImageJob j, {double height = 310}) => j.imageAsset != null
      ? _stitchImage(j.imageAsset!, height: height, fit: BoxFit.contain)
      : ExerciseArt(j.artworkId, height: height);
  @override
  Widget build(BuildContext context) {
    final s = widget.s, j = s.selectedJob;
    return _shell(
      s,
      'Candidate image review',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Text(
            'Image jobs  /  Candidate review',
            style: TextStyle(fontSize: 11, color: H.muted),
          ),
          Wrap(
            spacing: 20,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Heading('Candidate Image Review · ${j.exercise}', size: 29),
              Badge(j.status),
              const Badge('6 Nov 2026 · IST'),
            ],
          ),
          _adminSplit(
            Panel(
              padding: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: H.mint,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Candidate · Stage 01',
                          style: TextStyle(fontSize: 11),
                        ),
                        TextButton.icon(
                          onPressed: () => setState(() => grid = !grid),
                          icon: Icon(
                            grid ? Icons.grid_off : Icons.grid_4x4,
                            size: 16,
                          ),
                          label: const Text(
                            'Grid overlay',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (c) => Dialog(
                              child: Stack(
                                children: [
                                  InteractiveViewer(
                                    minScale: .5,
                                    maxScale: 4,
                                    child: candidate(j, height: 600),
                                  ),
                                  Positioned(
                                    right: 8,
                                    top: 8,
                                    child: IconButton(
                                      onPressed: () => Navigator.pop(c),
                                      icon: const Icon(Icons.close),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.zoom_in, size: 17),
                          label: const Text(
                            '100%',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Stack(
                    children: [
                      candidate(j, height: 330),
                      if (grid)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(painter: _GridPainter()),
                          ),
                        ),
                    ],
                  ),
                  _tiles([
                    _mintTile('Target muscle', s.selectedAdminExercise.muscle),
                    _mintTile('Equipment', s.selectedAdminExercise.equipment),
                    _mintTile('Image style', j.style),
                    _mintTile('Requested format', j.aspectRatio),
                    _mintTile('Review state', 'Sample candidate'),
                  ]),
                  Container(
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                      color: H.mint,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'IMAGE DESCRIPTION',
                          style: TextStyle(fontSize: 10, letterSpacing: .8),
                        ),
                        SizedBox(height: 12),
                        Text(
                          j.prompt,
                          style: TextStyle(fontSize: 12, height: 1.6),
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Bundled Stitch sample · Simulated generation',
                          style: TextStyle(fontSize: 10, color: H.muted),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            Column(
              children: gap([
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD6F4E9),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Draft Staging Notice',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      SizedBox(height: 16),
                      Text(
                        'Approval attaches the image to the draft. Publish the exercise separately.',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          height: 1.6,
                        ),
                      ),
                      SizedBox(height: 10),
                      Text(
                        'Approved artwork is staged with the exercise draft. It becomes available only after a separate publish action.',
                        style: TextStyle(fontSize: 13, height: 1.6),
                      ),
                    ],
                  ),
                ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: gap([
                      const Heading(
                        'Anatomical Verification',
                        subtitle:
                            'Review exercise pose and anatomy before approval.',
                        size: 22,
                      ),
                      for (var i = 0; i < 4; i++)
                        Material(
                          color: H.mint,
                          borderRadius: BorderRadius.circular(12),
                          child: CheckboxListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                            value: checks[i],
                            onChanged: (v) => setState(() => checks[i] = v!),
                            title: Text(
                              [
                                'Exercise pose',
                                'Anatomy & alignment',
                                'Hands & equipment',
                                'Sattvic visual tonality',
                              ][i],
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              [
                                'The pose matches the requested movement and its instructions.',
                                'Review the body, limbs and posture for visible rendering errors.',
                                'Equipment, grip and visible details are clear and coherent.',
                                'A calm background, balanced composition and clear movement.',
                              ][i],
                              style: const TextStyle(fontSize: 11, height: 1.5),
                            ),
                          ),
                        ),
                      Text(
                        'Review checklist: ${checks.where((v) => v).length} of 4',
                        style: const TextStyle(fontSize: 11),
                      ),
                      LinearProgressIndicator(
                        value: checks.where((v) => v).length / 4,
                        backgroundColor: H.mint,
                      ),
                    ]),
                  ),
                ),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: gap([
                      const Text(
                        'JOB ATTRIBUTION & SPECS',
                        style: TextStyle(fontSize: 10, letterSpacing: .8),
                      ),
                      Text('Target exercise: ${j.exercise}'),
                      Text('Catalog ID: ${j.exerciseId.toUpperCase()}'),
                      const Text('Style: Clear fitness illustration'),
                      const Text('Requested by: Administrator'),
                    ], space: 14),
                  ),
                ),
                Panel(
                  padding: 16,
                  child: Column(
                    children: gap([
                      ActionButton(
                        'Approve for draft',
                        icon: Icons.check_circle_outline,
                        onPressed:
                            j.status != 'Ready for review' ||
                                checks.any((v) => !v)
                            ? null
                            : () {
                                if (!s.approveImageJob()) return;
                                s.go('admin-editor');
                                toast(
                                  context,
                                  'Image attached to draft. Publish the exercise separately.',
                                );
                              },
                      ),
                      ActionButton(
                        'Regenerate',
                        secondary: true,
                        icon: Icons.refresh,
                        onPressed: () => s.go('admin-image'),
                      ),
                      ActionButton(
                        'Discard',
                        secondary: true,
                        icon: Icons.delete_outline,
                        onPressed: j.status != 'Ready for review'
                            ? null
                            : () async {
                                if (await confirm(
                                  context,
                                  'Discard candidate?',
                                  'This candidate will be removed from review.',
                                  action: 'Discard',
                                )) {
                                  j.status = 'Discarded';
                                  s.go('admin-jobs');
                                }
                              },
                      ),
                      TextButton(
                        onPressed: () => s.go('admin-jobs'),
                        child: const Text(
                          '← Back to Image Jobs Queue',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ], space: 10),
                  ),
                ),
              ], space: 18),
            ),
            leftFlex: 7,
            rightFlex: 5,
          ),
        ], space: 24),
      ),
      section: 'Image jobs',
      back: true,
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = H.green.withValues(alpha: .3)
      ..strokeWidth = .6;
    for (var i = 1; i < 8; i++) {
      c.drawLine(
        Offset(s.width * i / 8, 0),
        Offset(s.width * i / 8, s.height),
        p,
      );
      c.drawLine(
        Offset(0, s.height * i / 8),
        Offset(s.width, s.height * i / 8),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Jobs extends StatefulWidget {
  const _Jobs(this.s);
  final HealthState s;
  @override
  State<_Jobs> createState() => _JobsState();
}

class _JobsState extends State<_Jobs> {
  String query = '', filter = 'All jobs';
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final jobs = s.jobs
        .where(
          (j) =>
              j.exercise.toLowerCase().contains(query.toLowerCase()) &&
              (filter == 'All jobs' || j.status == filter),
        )
        .toList();
    return _shell(
      s,
      'Image jobs',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'Image Generation Jobs',
            eyebrow: 'Asset studio · IST zone',
            subtitle: 'A queue of exercise imagery for the FitTribe movement library.',
            size: 30,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 190,
              child: ActionButton(
                'New Image Job',
                icon: Icons.add,
                onPressed: () => s.go('admin-image'),
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth > 850
                  ? 4
                  : c.maxWidth > 450
                  ? 2
                  : 1;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (final tile in [
                    Stat(
                      '${s.jobs.length} / 20',
                      'Preview image allowance',
                      icon: Icons.pie_chart_outline,
                    ),
                    Stat(
                      '${s.jobs.where((j) => j.status == 'Generating').length} active',
                      'Sample queue',
                      icon: Icons.view_list_outlined,
                    ),
                    Stat(
                      '${s.jobs.where((j) => j.status == 'Ready for review').length}',
                      'Awaiting review',
                      icon: Icons.rate_review_outlined,
                    ),
                    const Stat(
                      'Preview',
                      'No paid usage',
                      icon: Icons.event_repeat,
                    ),
                  ])
                    SizedBox(
                      width: (c.maxWidth - (cols - 1) * 16) / cols,
                      child: tile,
                    ),
                ],
              );
            },
          ),
          Panel(
            padding: 18,
            child: _adminSplit(
              _stitchImage(
                'assets/stitch_images/5a6ee914fa0f694b.png',
                height: 220,
                fit: BoxFit.contain,
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  const Badge('SAMPLE EXERCISE ARTWORK'),
                  const Heading('A consistent movement library', size: 23),
                  const Text(
                    'Use clear exercise illustrations, neutral backgrounds and a calm palette. Every candidate is reviewed before it is attached to an exercise draft.',
                    style: TextStyle(height: 1.6),
                  ),
                  const Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Badge('Clear pose'),
                      Badge('Neutral background'),
                      Badge('Human review'),
                    ],
                  ),
                ], space: 14),
              ),
              leftFlex: 5,
              rightFlex: 7,
            ),
          ),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Filter by exercise name…',
              prefixIcon: Icon(Icons.search),
              fillColor: Colors.white,
            ),
            onChanged: (v) => setState(() => query = v),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in [
                'All jobs',
                'Ready for review',
                'Generating',
                'Queued',
                'Failed',
                'Approved',
              ])
                ChoiceChip(
                  label: Text(
                    '$f (${f == 'All jobs' ? s.jobs.length : s.jobs.where((j) => j.status == f).length})',
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: filter == f,
                  onSelected: (_) => setState(() => filter = f),
                ),
            ],
          ),
          Panel(
            padding: 0,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(H.mint),
                dataRowMinHeight: 82,
                dataRowMaxHeight: 116,
                columnSpacing: 24,
                columns: [
                  for (final label in [
                    'EXERCISE',
                    'REQUESTED · IST',
                    'STATUS',
                    'DETAILS',
                    'ACTIONS',
                  ])
                    DataColumn(
                      label: Text(
                        label,
                        style: const TextStyle(fontSize: 10, color: H.muted),
                      ),
                    ),
                ],
                rows: jobs
                    .map(
                      (j) => DataRow(
                        cells: [
                          DataCell(
                            SizedBox(
                              width: 160,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(j.exercise, style: H.serif(17)),
                                  const SizedBox(height: 5),
                                  Text(
                                    j.id.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 9,
                                      color: H.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const DataCell(
                            Text(
                              '6 Nov 2026\n7:30 PM IST',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          DataCell(
                            Badge(
                              j.status,
                              color: j.status == 'Failed' ? H.apricot : H.green,
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 165,
                              child: Text(
                                j.status == 'Failed'
                                    ? j.feedback
                                    : j.status == 'Generating'
                                    ? 'Sample generation in progress'
                                    : j.status == 'Queued'
                                    ? 'Sample job waiting in queue'
                                    : j.status == 'Approved'
                                    ? 'Attached to exercise draft'
                                    : 'Fitness illustration · sample',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 145,
                              child: TextButton(
                                onPressed: () {
                                  s.selectedJobId = j.id;
                                  s.selectedAdminId = j.exerciseId;
                                  if (j.status == 'Failed') {
                                    showDialog<void>(
                                      context: context,
                                      builder: (c) => AlertDialog(
                                        title: const Text('Image job failed'),
                                        content: Text(j.feedback),
                                        actions: [
                                          TextButton(
                                            onPressed: () {
                                              Navigator.pop(c);
                                              s.go('admin-editor');
                                            },
                                            child: const Text(
                                              'Upload manual image',
                                            ),
                                          ),
                                          FilledButton(
                                            onPressed: () {
                                              Navigator.pop(c);
                                              s.go('admin-image');
                                            },
                                            child: const Text('Retry'),
                                          ),
                                        ],
                                      ),
                                    );
                                  } else if (j.status == 'Ready for review') {
                                    s.go('admin-image-review');
                                  } else {
                                    toast(
                                      context,
                                      '${j.status} · Sample job status. Live processing is not connected.',
                                    );
                                  }
                                },
                                child: Text(
                                  j.status == 'Failed'
                                      ? 'Upload / retry'
                                      : j.status == 'Ready for review'
                                      ? 'Review candidate →'
                                      : 'View status',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
          if (jobs.isEmpty) const Note('No jobs match this filter.'),
          const Note(
            'Local preview queue. AI requests and background job processing are not connected.',
            icon: Icons.science_outlined,
          ),
        ], space: 24),
      ),
      section: 'Image jobs',
    );
  }
}

class _Users extends StatefulWidget {
  const _Users(this.s);
  final HealthState s;
  @override
  State<_Users> createState() => _UsersState();
}

class _UsersState extends State<_Users> {
  final phone = TextEditingController();
  bool searched = false, found = false;
  @override
  void dispose() {
    phone.dispose();
    super.dispose();
  }

  Future<void> reset() async {
    final temp = TextEditingController();
    final key = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Confirm Temporary Password Reset', style: H.serif(24)),
        backgroundColor: Colors.white,
        content: SizedBox(
          width: 520,
          child: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Panel(
                  color: H.mint,
                  padding: 18,
                  child: Row(
                    children: [
                      CircleAvatar(backgroundColor: H.bg, child: Text('AS')),
                      SizedBox(width: 14),
                      Expanded(child: Text('Arjun Sharma\n+91 98••• ••210')),
                      Text('USR-IN-84920', style: TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
                TextFormField(
                  controller: temp,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Temporary password',
                  ),
                  validator: (v) =>
                      (v ?? '').length < 8 ? 'Use at least 8 characters' : null,
                ),
                const Note(
                  'Existing sessions will be signed out. The user will choose a new password.',
                ),
                const Text(
                  'Local preview: no real user sessions or credentials are changed.',
                  style: TextStyle(fontSize: 12, color: H.muted),
                ),
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(c, true);
            },
            child: const Text('Confirm reset'),
          ),
        ],
      ),
    );
    // Let the closing dialog finish before disposing its controller.
    Future<void>.delayed(const Duration(milliseconds: 350), temp.dispose);
    if (result == true) {
      widget.s.resetRequested = true;
      widget.s.requiresPasswordChange = true;
      widget.s.changed();
      if (mounted) {
        toast(
          context,
          'Sample account reset. The next user preview requires a new password.',
        );
      }
    }
  }

  void search() {
    if (!validPhone(phone.text)) {
      toast(context, 'Enter a valid 10-digit Indian mobile number.');
      return;
    }
    setState(() {
      searched = true;
      found = phone.text == '9876543210';
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return _shell(
      s,
      'User password reset',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'Account Security & Password Management',
            eyebrow: 'IDENTITY & CREDENTIAL GOVERNANCE  /  USER ACCESS',
            subtitle: 'Locate an account and help its owner restore access.',
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading('Exact Indian Mobile Number Lookup', size: 22),
                const Text(
                  'Enter a complete 10-digit number to find the matching account.',
                ),
                LayoutBuilder(
                  builder: (context, c) {
                    final field = TextField(
                      controller: phone,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(10),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Exact Indian mobile number',
                        prefixText: '+91  ',
                      ),
                      onSubmitted: (_) => search(),
                    );
                    final button = ActionButton(
                      'Search user',
                      icon: Icons.search,
                      onPressed: search,
                    );
                    return c.maxWidth > 600
                        ? Row(
                            children: [
                              Expanded(child: field),
                              const SizedBox(width: 20),
                              SizedBox(width: 190, child: button),
                            ],
                          )
                        : Column(children: gap([field, button]));
                  },
                ),
                const Note(
                  'Sample lookup: 9876543210. Search only matches this fictional account.',
                ),
                if (searched && !found)
                  const Text(
                    'No account found. Check the complete mobile number.',
                  ),
              ]),
            ),
          ),
          _adminSplit(
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  const Heading(
                    'Selected User Profile',
                    eyebrow: 'ACCOUNT DETAILS',
                    size: 23,
                  ),
                  if (!found) ...[
                    const SizedBox(height: 30),
                    const Icon(
                      Icons.person_search_outlined,
                      size: 52,
                      color: H.green,
                    ),
                    const Text('The matching account will appear here.'),
                    const SizedBox(height: 60),
                  ] else ...[
                    Row(
                      children: [
                        const CircleAvatar(
                          radius: 32,
                          backgroundColor: H.mint,
                          child: Text('AS', style: TextStyle(fontSize: 22)),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Arjun Sharma', style: H.serif(25)),
                              const Text('+91 98••• ••210'),
                            ],
                          ),
                        ),
                        const Badge('Active'),
                      ],
                    ),
                    _tiles([
                      _mintTile('REGION', 'India · +91', icon: Icons.public),
                      _mintTile(
                        'TIME ZONE',
                        'IST · UTC+05:30',
                        icon: Icons.schedule,
                      ),
                      _mintTile(
                        'ACCOUNT ACCESS',
                        s.resetRequested
                            ? 'New password required'
                            : 'Password sign-in',
                        icon: Icons.lock_outline,
                      ),
                      _mintTile(
                        'ACCOUNT ID',
                        'USR-IN-84920',
                        icon: Icons.badge_outlined,
                      ),
                    ]),
                    const Divider(),
                    const Text(
                      'Reset account access',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const Text(
                      'Set a temporary password and ask the account owner to choose a new one when they next log in.',
                    ),
                    ActionButton(
                      'Reset password',
                      icon: Icons.lock_reset,
                      onPressed: reset,
                    ),
                    if (s.resetRequested)
                      const Note(
                        'Reset requested in preview. A new password is required on the next user preview.',
                      ),
                  ],
                ], space: 22),
              ),
            ),
            Column(
              children: gap([
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: gap([
                      const Heading('Credential Guardrails', size: 22),
                      for (final entry in [
                        'The existing password is never displayed.',
                        'Existing sessions are signed out after a reset.',
                        'The user chooses a new password before continuing.',
                      ])
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.shield_outlined,
                              color: H.green,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                entry,
                                style: const TextStyle(height: 1.5),
                              ),
                            ),
                          ],
                        ),
                    ], space: 22),
                  ),
                ),
                const Panel(
                  color: H.mint,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.support_agent, size: 30),
                      SizedBox(height: 12),
                      Text(
                        'Access support',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'This workspace supports account access. Private workout and health records are not shown here.',
                        style: TextStyle(height: 1.6),
                      ),
                    ],
                  ),
                ),
              ], space: 20),
            ),
            leftFlex: 7,
            rightFlex: 4,
          ),
        ], space: 26),
      ),
      section: 'Users',
    );
  }
}

class _Reports extends StatefulWidget {
  const _Reports(this.s);
  final HealthState s;
  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  String filter = 'All reports';
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final visible = filter == 'All reports' || filter == s.reportStatus;
    return _shell(
      s,
      'Report review',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'Trust & Community Safeguards',
            eyebrow: 'REPORTS & SAFETY  /  PEER MODERATION QUEUE',
            subtitle: 'Review submitted reports with care and context.',
          ),
          _adminSplit(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                Panel(
                  padding: 16,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final value in [
                        'All reports',
                        'Pending',
                        'Reviewed',
                        'Resolved',
                        'Action taken',
                      ])
                        ChoiceChip(
                          label: Text(
                            value,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: filter == value,
                          onSelected: (_) => setState(() => filter = value),
                        ),
                    ],
                  ),
                ),
                Panel(
                  padding: 0,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.all(H.mint),
                      dataRowMinHeight: 100,
                      dataRowMaxHeight: 130,
                      columnSpacing: 18,
                      columns: [
                        for (final label in [
                          'Reporting /\nReported',
                          'Category / Reason',
                          'Submitted\n(IST)',
                          'Status',
                        ])
                          DataColumn(
                            label: Text(
                              label,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                      rows: visible
                          ? [
                              DataRow(
                                color: WidgetStateProperty.all(
                                  H.mint.withValues(alpha: .5),
                                ),
                                cells: [
                                  const DataCell(
                                    Text(
                                      'Arjun Sharma\n→ Kabir',
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.8,
                                      ),
                                    ),
                                  ),
                                  const DataCell(
                                    Text(
                                      'Unwanted invitations',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  const DataCell(
                                    Text(
                                      '5 Nov 2026\n4:30 PM IST',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  DataCell(Badge(s.reportStatus)),
                                ],
                              ),
                            ]
                          : [],
                    ),
                  ),
                ),
                if (!visible)
                  const Note('No sample reports match this status.'),
                const Panel(
                  color: H.mint,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.policy_outlined, size: 28),
                      SizedBox(width: 15),
                      Expanded(
                        child: Text(
                          'Peer conduct & connection\nRespectful invitations help keep the community welcoming. Review the submitted context before taking action.',
                          style: TextStyle(height: 1.6),
                        ),
                      ),
                    ],
                  ),
                ),
              ], space: 18),
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  const Badge('CASE FILE'),
                  const Heading('Case #IH-0042 · Evidence Review', size: 25),
                  const Text(
                    'Submitted by Arjun Sharma on 5 Nov 2026, 4:30 PM IST',
                    style: TextStyle(fontSize: 11),
                  ),
                  _tiles([
                    _mintTile('REPORTED USER', 'Kabir'),
                    _mintTile('CATEGORY', 'Unwanted invitations'),
                  ]),
                  const Panel(
                    color: H.mint,
                    padding: 17,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Violation category details',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Repeated connection invitations after the recipient declined.',
                          style: TextStyle(height: 1.6),
                        ),
                      ],
                    ),
                  ),
                  const Text(
                    'SUBMITTED REPORT EVIDENCE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                  const Panel(
                    color: H.mint,
                    padding: 17,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Submitter’s written statement',
                          style: TextStyle(fontSize: 11),
                        ),
                        SizedBox(height: 12),
                        Text(
                          '“I received repeated invitations after declining. Please review this connection.”',
                          style: TextStyle(
                            fontSize: 16,
                            fontStyle: FontStyle.italic,
                            height: 1.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Note(
                    'Only evidence submitted with this report is shown here. Private health records are not included.',
                    icon: Icons.shield_outlined,
                  ),
                  const SizedBox(height: 12),
                  ActionButton(
                    'Mark reviewed',
                    secondary: true,
                    onPressed: () {
                      s.reportStatus = 'Reviewed';
                      s.changed();
                    },
                  ),
                  ActionButton(
                    s.accountRestricted
                        ? 'Account restricted'
                        : 'Restrict account',
                    secondary: true,
                    icon: Icons.block,
                    onPressed: s.accountRestricted
                        ? null
                        : () async {
                            if (await confirm(
                              context,
                              'Restrict Kabir’s account?',
                              'This sample account will be marked restricted.',
                              action: 'Restrict',
                            )) {
                              s.accountRestricted = true;
                              s.reportStatus = 'Action taken';
                              s.changed();
                            }
                          },
                  ),
                  ActionButton(
                    'Resolve report',
                    icon: Icons.check_circle_outline,
                    onPressed: () async {
                      if (await confirm(
                        context,
                        'Resolve this report?',
                        'Mark this sample report as resolved.',
                        action: 'Resolve',
                      )) {
                        s.reportStatus = 'Resolved';
                        s.changed();
                      }
                    },
                  ),
                ], space: 20),
              ),
            ),
            leftFlex: 6,
            rightFlex: 5,
          ),
        ], space: 26),
      ),
      section: 'Reports',
    );
  }
}

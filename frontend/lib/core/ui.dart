import 'connected_state.dart';
import '../features/device_settings.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'state.dart';

abstract final class H {
  static const bg = Color(0xFFE6FFF5),
      paper = Color(0xFFFFFFFF),
      green = Color(0xFF2C5847),
      ink = Color(0xFF032019),
      mint = Color(0xFFDBFBEF),
      sage = Color(0xFFE8EEE1),
      muted = Color(0xFF414944),
      line = Color(0xFFD8E6DD),
      apricot = Color(0xFFD88454);
  static TextStyle serif(double size, {Color color = ink}) => TextStyle(
    fontFamily: 'Noto Serif',
    fontSize: size,
    height: 1.25,
    fontWeight: FontWeight.w500,
    color: color,
    letterSpacing: -.6,
  );
  static ThemeData get theme => ThemeData(
    useMaterial3: true,
    fontFamily: 'DM Sans',
    scaffoldBackgroundColor: bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: green,
      primary: green,
      surface: paper,
      onSurface: ink,
    ),
    textTheme: const TextTheme(
      bodyMedium: TextStyle(fontSize: 14, height: 1.5, color: ink),
      bodyLarge: TextStyle(fontSize: 16, height: 1.5, color: ink),
    ),
    dividerColor: line,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: mint,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: green),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: green,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontFamily: 'DM Sans',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: green,
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final mark = Container(
      width: compact ? 38 : 64,
      height: compact ? 38 : 64,
      decoration: const BoxDecoration(color: H.mint, shape: BoxShape.circle),
      child: Padding(
        padding: EdgeInsets.all(compact ? 7 : 12),
        child: Icon(Icons.eco_outlined, size: compact ? 24 : 40, color: H.ink),
      ),
    );
    if (compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          const SizedBox(width: 10),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('FitTribe', style: H.serif(23)),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        mark,
        const SizedBox(height: 15),
        Text('FitTribe', style: H.serif(29)),
        const SizedBox(height: 7),
        const Text(
          '•  LONGEVITY & VITALITY  •',
          style: TextStyle(color: H.muted, fontSize: 10, letterSpacing: 1.7),
        ),
      ],
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.color = H.paper,
    this.padding = 22,
  });
  final Widget child;
  final Color color;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: H.ink.withValues(alpha: .035),
          blurRadius: 20,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class Heading extends StatelessWidget {
  const Heading(
    this.title, {
    super.key,
    this.subtitle,
    this.eyebrow,
    this.size = 28,
  });
  final String title;
  final String? subtitle, eyebrow;
  final double size;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (eyebrow != null) ...[
        Text(
          eyebrow!.toUpperCase(),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.6,
            color: H.muted,
          ),
        ),
        const SizedBox(height: 8),
      ],
      Text(title, style: H.serif(size)),
      if (subtitle != null) ...[
        const SizedBox(height: 8),
        Text(subtitle!, style: const TextStyle(color: H.muted, height: 1.6)),
      ],
    ],
  );
}

class ActionButton extends StatelessWidget {
  const ActionButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.secondary = false,
    this.icon,
    this.trailingIcon = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool secondary, trailingIcon;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null && !trailingIcon) ...[
          Icon(icon, size: 18),
          const SizedBox(width: 9),
        ],
        Flexible(child: Text(label, textAlign: TextAlign.center)),
        if (icon != null && trailingIcon) ...[
          const SizedBox(width: 9),
          Icon(icon, size: 18),
        ],
      ],
    );
    return SizedBox(
      width: double.infinity,
      child: secondary
          ? OutlinedButton(onPressed: onPressed, child: child)
          : FilledButton(onPressed: onPressed, child: child),
    );
  }
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.icon = Icons.info_outline});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: H.sage.withValues(alpha: .7),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: H.green),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, color: H.muted, height: 1.5),
          ),
        ),
      ],
    ),
  );
}

class Badge extends StatelessWidget {
  const Badge(this.text, {super.key, this.color = H.green});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );
}

class Field extends StatelessWidget {
  const Field(
    this.label, {
    super.key,
    this.controller,
    this.hint,
    this.keyboardType,
    this.validator,
    this.onChanged,
    this.maxLines = 1,
    this.prefix,
  });
  final String label;
  final TextEditingController? controller;
  final String? hint;
  final TextInputType? keyboardType;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final Widget? prefix;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: H.muted,
        ),
      ),
      const SizedBox(height: 7),
      TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        validator: validator,
        onChanged: onChanged,
        maxLines: maxLines,
        decoration: InputDecoration(hintText: hint, prefixIcon: prefix),
      ),
    ],
  );
}

class Stat extends StatelessWidget {
  const Stat(
    this.value,
    this.label, {
    super.key,
    this.icon = Icons.insights_outlined,
  });
  final String value, label;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Panel(
    padding: 18,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: H.green),
        const SizedBox(height: 15),
        Text(
          value,
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w700,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 12, color: H.muted)),
      ],
    ),
  );
}

List<Widget> gap(List<Widget> children, {double space = 18}) => [
  for (var i = 0; i < children.length; i++) ...[
    if (i > 0) SizedBox(height: space),
    children[i],
  ],
];
void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'Confirm',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title, style: H.serif(22)),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class HealthShell extends StatelessWidget {
  const HealthShell({
    super.key,
    required this.state,
    required this.title,
    required this.child,
    this.section = 'Today',
    this.showBack = false,
    this.admin = false,
    this.action,
  });
  final HealthState state;
  final String title, section;
  final Widget child;
  final bool showBack, admin;
  final Widget? action;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final wide = c.maxWidth >= 900;
      final labels = admin
          ? ['Exercises', 'Image jobs', 'Users', 'Reports']
          : ['Today', 'Habits', 'Exercise', 'Progress', 'Peers'];
      final routes = admin
          ? ['admin-catalog', 'admin-jobs', 'admin-users', 'admin-reports']
          : ['today', 'habits', 'exercises', 'progress', 'peers'];
      final icons = admin
          ? [
              Icons.fitness_center,
              Icons.photo_library_outlined,
              Icons.people_outline,
              Icons.analytics_outlined,
            ]
          : [
              Icons.today_outlined,
              Icons.checklist_outlined,
              Icons.fitness_center,
              Icons.insights_outlined,
              Icons.groups_outlined,
            ];
      if (!state.extendedFeatures) {
        for (var i = routes.length - 1; i >= 0; i--) {
          if ({'peers', 'admin-jobs', 'admin-reports'}.contains(routes[i])) {
            routes.removeAt(i); labels.removeAt(i); icons.removeAt(i);
          }
        }
      }
      final selected = math.max(0, labels.indexOf(section));
      const mobileNavRoutes = {
        'today',
        'habits',
        'habit-detail',
        'exercises',
        'progress',
        'tracked',
        'generate-summary',
        'saved-summaries',
        'peers',
      };
      Widget avatar() => IconButton(
        tooltip: admin ? 'Log out' : 'Profile and settings',
        onPressed: admin ? state.logout : () => state.go('settings'),
        icon: const CircleAvatar(
          radius: 18,
          backgroundColor: H.ink,
          child: Icon(Icons.person_outline, size: 21, color: Colors.white),
        ),
      );
      final header = Material(
        color: H.bg,
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? 28 : 16),
            child: Row(
              children: [
                if (wide)
                  Expanded(
                    child: Row(
                      children: [
                        if (showBack)
                          IconButton(
                            tooltip: 'Back',
                            onPressed: state.back,
                            icon: const Icon(Icons.arrow_back, size: 20),
                          ),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: H.mint,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              admin
                                  ? 'CONSOLE WORKSPACE  /  Admin workspace'
                                  : 'Your daily rhythm · IST',
                              style: const TextStyle(
                                fontSize: 11,
                                color: H.ink,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (showBack) ...[
                  IconButton(
                    tooltip: 'Back',
                    onPressed: state.back,
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Expanded(child: Text(title, style: H.serif(18), maxLines: 2)),
                ] else
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: GestureDetector(
                                onLongPress: state is ConnectedState
                                    ? () => openDeviceSettings(
                                        context,
                                        state as ConnectedState,
                                      )
                                    : null,
                                child: Text(
                                  section == 'Progress' || section == 'Peers'
                                      ? section
                                      : 'FitTribe',
                                  style: H.serif(21),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: H.sage,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: const Text(
                                'IST',
                                style: TextStyle(fontSize: 10, color: H.muted),
                              ),
                            ),
                          ],
                        ),
                        if (section != 'Progress' && section != 'Peers')
                          Text(
                            section == 'Exercise'
                                ? 'Exercise Library'
                                : section,
                            style: const TextStyle(
                              fontSize: 11,
                              letterSpacing: .5,
                            ),
                          ),
                      ],
                    ),
                  ),
                ?action,
                if (!admin && !showBack)
                  IconButton(
                    tooltip: 'Reminders',
                    onPressed: () => state.go('reminders'),
                    icon: const Icon(Icons.notifications_none, size: 22),
                  ),
                if (wide && !admin)
                  IconButton(
                    tooltip: 'Review your week',
                    onPressed: () => state.go('generate-summary'),
                    icon: const Icon(Icons.calendar_today_outlined, size: 19),
                  ),
                avatar(),
              ],
            ),
          ),
        ),
      );
      final body = Column(
        children: [
          header,
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey(state.route),
              padding: EdgeInsets.fromLTRB(
                wide ? 28 : 20,
                wide ? 22 : 16,
                wide ? 28 : 20,
                30,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      child,
                      const SizedBox(height: 24),
                      Center(
                        child: Text(
                          state.isPreview
                              ? 'LOCAL PREVIEW · Sample data · Changes reset on restart'
                              : 'FITTRIBE · All dates and schedules use IST',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 9,
                            color: H.muted,
                            letterSpacing: .2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              if (wide)
                Material(
                  color: H.mint,
                  child: SizedBox(
                    width: c.maxWidth >= 1200 ? 288 : 228,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: H.ink,
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: const Icon(
                                  Icons.spa_outlined,
                                  color: Colors.white,
                                  size: 27,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    GestureDetector(
                                      onLongPress: state is ConnectedState
                                          ? () => openDeviceSettings(
                                              context,
                                              state as ConnectedState,
                                            )
                                          : null,
                                      child: Text(
                                        'FitTribe',
                                        style: H.serif(23),
                                      ),
                                    ),
                                    Text(
                                      admin
                                          ? 'ADMIN CONSOLE'
                                          : 'SATTVIC RHYTHM',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        letterSpacing: .8,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 30),
                          for (var i = 0; i < labels.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: ListTile(
                                minTileHeight: 46,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                tileColor: i == selected ? H.green : null,
                                leading: Icon(
                                  icons[i],
                                  color: i == selected ? Colors.white : H.ink,
                                  size: 21,
                                ),
                                title: Text(
                                  labels[i],
                                  style: TextStyle(
                                    color: i == selected ? Colors.white : H.ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                onTap: () => state.go(routes[i]),
                              ),
                            ),
                          const Spacer(),
                          Panel(
                            padding: 17,
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 21,
                                      backgroundColor: H.ink,
                                      child: Text(
                                        admin
                                            ? 'AP'
                                            : state.displayName.isEmpty
                                            ? 'A'
                                            : state.displayName.substring(0, 1),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            admin
                                                ? 'Administrator'
                                                : state.displayName,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            admin
                                                ? 'Admin role · IST'
                                                : 'IST · Indian metric',
                                            style: const TextStyle(
                                              fontSize: 10,
                                              color: H.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                TextButton(
                                  onPressed: admin
                                      ? state.logout
                                      : () => state.go('settings'),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          admin
                                              ? 'Log out'
                                              : 'Profile & Settings',
                                          style: const TextStyle(fontSize: 11),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Icon(
                                        admin ? Icons.logout : Icons.tune,
                                        size: 17,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Expanded(child: body),
            ],
          ),
        ),
        bottomNavigationBar:
            wide || (!admin && !mobileNavRoutes.contains(state.route))
            ? null
            : SafeArea(
                top: false,
                child: Material(
                  color: H.bg,
                  child: SizedBox(
                    height: 76,
                    child: Row(
                      children: [
                        for (var i = 0; i < labels.length; i++)
                          Expanded(
                            child: InkWell(
                              onTap: () => state.go(routes[i]),
                              child: Semantics(
                                selected: i == selected,
                                button: true,
                                label: '${labels[i]} navigation',
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      icons[i],
                                      size: 24,
                                      color: i == selected ? H.ink : H.muted,
                                    ),
                                    const SizedBox(height: 7),
                                    Text(
                                      labels[i],
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: i == selected ? H.ink : H.muted,
                                        fontWeight: i == selected
                                            ? FontWeight.w600
                                            : FontWeight.w400,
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
                ),
              ),
      );
    },
  );
}

class AdaptiveColumns extends StatelessWidget {
  const AdaptiveColumns({
    super.key,
    required this.main,
    required this.side,
    this.ratio = 2,
  });
  final Widget main, side;
  final int ratio;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => c.maxWidth > 700
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: ratio, child: main),
              const SizedBox(width: 24),
              Expanded(child: side),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([main, side], space: 22),
          ),
  );
}

/// Artwork exported from the original Google Stitch screens.
class ExerciseArt extends StatelessWidget {
  const ExerciseArt(this.id, {super.key, this.height = 150});
  final String id;
  final double height;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Illustration of ${exerciseById(id).name}',
    image: true,
    child: Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: H.mint,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: id == 'press'
          ? Image.asset(
              'assets/stitch_images/de58342e48d7fe79.png',
              fit: BoxFit.contain,
            )
          : Padding(
              padding: EdgeInsets.all(height * .25),
              child: SvgPicture.asset(
                'assets/stitch_vectors/${['squat', 'plank', 'lunge'].contains(id) ? id : 'squat'}.svg',
              ),
            ),
    ),
  );
}

class MetricChart extends StatelessWidget {
  const MetricChart({
    super.key,
    required this.values,
    required this.labels,
    required this.unit,
    this.reps,
  });
  final List<double> values;
  final List<String> labels;
  final String unit;
  final List<int>? reps;
  @override
  Widget build(BuildContext context) {
    final maxValue = values.isEmpty
        ? 1.0
        : math.max(1.0, (values.reduce(math.max) * 1.2).ceilToDouble());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(unit, style: const TextStyle(fontSize: 11, color: H.muted)),
        const SizedBox(height: 14),
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 30,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      maxValue.toStringAsFixed(0),
                      style: const TextStyle(fontSize: 10, color: H.muted),
                    ),
                    const Text(
                      '0',
                      style: TextStyle(fontSize: 10, color: H.muted),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < values.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${values[i].toStringAsFixed(values[i] % 1 == 0 ? 0 : 1)}${reps == null ? '' : ' × ${reps![i]}'}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          height: (values[i] / maxValue * 110).clamp(2, 110),
                          width: 32,
                          decoration: BoxDecoration(
                            color: i == values.length - 1
                                ? H.green
                                : H.green.withValues(alpha: .35),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(6),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          labels[i],
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 9, color: H.muted),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Workout date · IST',
          style: TextStyle(fontSize: 10, color: H.muted),
        ),
      ],
    );
  }
}

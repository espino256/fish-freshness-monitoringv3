import 'package:flutter/material.dart';

class GuideStep {
  const GuideStep(this.title, this.body, this.icon);
  final String title, body;
  final IconData icon;
}

const studentGuide = <GuideStep>[
  GuideStep(
    'Start your session',
    'On the station bar at the top, press "Start my session". Everything '
        'captured while your session is on is credited to you. Using a '
        "classmate's station? Press Walk-in and type your name and section.",
    Icons.play_arrow_rounded,
  ),
  GuideStep(
    'Open Camera & AI Inspection',
    'Choose it in the left menu (or "Inspect" at the bottom on a phone).',
    Icons.photo_camera_outlined,
  ),
  GuideStep(
    'Pick the fish part',
    'Select Gills, Eyes or Skin / Scales to match what you will photograph. '
        'Type the Fish / Session ID (for example FISH001) so photos of the '
        'same fish stay together.',
    Icons.touch_app_outlined,
  ),
  GuideStep(
    'Take or upload the photo',
    'Press Capture Photo, or Upload from Gallery. Fill the frame with that '
        'part only, in good light, without blur.',
    Icons.add_a_photo_outlined,
  ),
  GuideStep(
    'Read the result',
    'The AI shows Fresh, Moderate or Spoiled with a score. 85% or higher '
        'means the AI is fairly sure. "Unable to classify" means retake the '
        'photo. Press "Explain this result" for a plain-language explanation.',
    Icons.science_outlined,
  ),
  GuideStep(
    'Add a pH reading (optional)',
    'Under Associated pH, choose "Select from History" to link a pH '
        'measurement of the same fish. Use "Record pH Measurement" on the '
        'Dashboard to save one from the sensor.',
    Icons.water_drop_outlined,
  ),
  GuideStep(
    'Save and check History',
    'The result saves automatically (or press "Save inspection to History"). '
        'Open History to see every result. Tap the eye icon on a row to see '
        'the photo, the AI result and what it means.',
    Icons.history,
  ),
  GuideStep(
    'End your session',
    'When you are done, press "End session" on the station bar so the next '
        'student is credited for their own work. Sessions also end after 20 '
        'minutes without activity.',
    Icons.stop_circle_outlined,
  ),
];

const facultyGuide = <GuideStep>[
  GuideStep(
    'Watch the station bar',
    'It shows who holds the station. You can take over, end a session, or '
        'start a walk-in for a student without an account.',
    Icons.science_outlined,
  ),
  GuideStep(
    'Assign unclaimed captures',
    'Photos taken while nobody held the station go to "Unclaimed captures". '
        'Open it and credit each photo to the right student.',
    Icons.assignment_ind_outlined,
  ),
  GuideStep(
    'Answer help requests',
    'Account menu (top right) > Help & complaints > Inbox. Tap a request, '
        'choose Accepted, Resolved, Rejected or Escalated, and write a reply.',
    Icons.help_outline,
  ),
];

/// Step-by-step "How to use" guide for students (and faculty extras).
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key, this.faculty = false});
  final bool faculty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget section(String title, List<GuideStep> steps) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text(title, style: theme.textTheme.titleLarge),
        ),
        for (var i = 0; i < steps.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: CircleAvatar(child: Text('${i + 1}')),
              title: Row(
                children: [
                  Icon(steps[i].icon, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      steps[i].title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(steps[i].body),
              ),
            ),
          ),
      ],
    );
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(title: const Text('How to use AquaSense')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              section('Inspecting a fish', studentGuide),
              if (faculty) section('For faculty', facultyGuide),
              const SizedBox(height: 8),
              Text(
                'The AI is experimental. Always confirm by looking at, '
                'touching and smelling the fish, and by its pH reading.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

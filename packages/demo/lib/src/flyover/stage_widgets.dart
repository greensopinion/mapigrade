import 'package:flutter/material.dart';

import 'stages.dart';

/// Magenta with a white border: it contrasts with all four styles.
const routeColor = Color(0xffd6007e);
const startColor = Color(0xff1b8a3a);
const finishColor = Color(0xffd32f2f);

const pinSize = 40.0;
const bubbleWidth = 260.0;

/// The room above the start pin; the bubble sizes to its text within it.
const bubbleHeight = 150.0;

/// A pin whose tip is at the bottom center. With two colors, the left half
/// has the first and the right half the second.
class StagePin extends StatelessWidget {
  const StagePin({super.key, required this.colors});

  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.location_on, size: pinSize, color: Colors.white);
    if (colors.length == 1) {
      return Icon(Icons.location_on, size: pinSize, color: colors.single);
    }
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        colors: [colors[0], colors[0], colors[1], colors[1]],
        stops: const [0, 0.5, 0.5, 1],
      ).createShader(bounds),
      child: icon,
    );
  }
}

/// The start pin of [stage] with its bubble above it. The pin's tip is the
/// bottom center.
class StageStart extends StatelessWidget {
  const StageStart(this.stage, {super.key});

  final Stage stage;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      StageBubble(stage),
      StagePin(
        colors: stage.isLoop
            ? const [startColor, finishColor]
            : const [startColor],
      ),
    ],
  );
}

/// The facts of [stage].
class StageBubble extends StatelessWidget {
  const StageBubble(this.stage, {super.key});

  final Stage stage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final route = stage.isLoop
        ? 'Starts and finishes in ${stage.start}'
        : '${stage.start} – ${stage.finish}';
    return Container(
      width: bubbleWidth,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The race, so that "Stage 9" means something on its own.
          Text(
            raceName,
            style: theme.labelSmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text('Stage ${stage.number}', style: theme.titleSmall),
          Text(route, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            '${_km(stage.distanceKm)} km · ${stage.type}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            'Winner: ${stage.winner}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// 21.0 as "21", 146.8 as "146.8".
String _km(double km) =>
    km == km.roundToDouble() ? km.round().toString() : km.toString();

/// The leader's yellow, with a black border: it stands out on the route's
/// magenta and on all four styles.
const _riderColor = Color(0xffffd400);
const riderSize = 34.0;

/// The rider on the route.
class RiderDot extends StatelessWidget {
  const RiderDot({super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: riderSize,
    child: Semantics(
      label: 'Rider',
      child: const DecoratedBox(
        decoration: BoxDecoration(
          color: _riderColor,
          shape: BoxShape.circle,
          border: Border.fromBorderSide(
            BorderSide(color: Colors.black, width: 2),
          ),
          boxShadow: [BoxShadow(blurRadius: 4, color: Colors.black38)],
        ),
        child: Icon(Icons.directions_bike, size: 20, color: Colors.black),
      ),
    ),
  );
}

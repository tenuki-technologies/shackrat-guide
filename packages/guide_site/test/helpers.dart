import 'package:guide_data/guide_data.dart';

final read = DateTime.utc(2026, 10, 12);

/// What [source] says about a repeater, read on [at] (default [read]).
SourceFacts said(
  String source, {
  String? callsign = 'W0TST',
  String? grid,
  int outputHz = 146940000,
  int? inputHz,
  bool inputAssumed = false,
  Tone? tone,
  Set<RepeaterMode>? modes,
  Location? location,
  RepeaterStatus? status,
  String? owner,
  DateTime? at,
  EvidenceHow how = EvidenceHow.fetched,
}) => SourceFacts(
  source: source,
  callsign: callsign,
  grid: grid,
  outputHz: outputHz,
  pages: [
    Evidence(
      url: Uri.parse('https://$source/repeaters'),
      retrievedAt: at ?? read,
      how: how,
    ),
  ],
  inputHz: inputHz,
  inputAssumed: inputAssumed,
  accessTone: tone,
  modes: modes,
  location: location,
  status: status,
  owner: owner,
);

/// ShackRat Guide's crawler.
///
/// So far: where it starts (the clubs it's given) and where it never goes
/// (the hosts it's blocked from). Fetching, politeness (robots.txt, a
/// gentle rate) and extraction come after, and each asks the block list
/// first -- for every address it follows, a redirect's included.
library;

export 'src/club_finder.dart';
export 'src/club_guesser.dart';
export 'src/club_links.dart';
export 'src/club_match.dart';
export 'src/club_site.dart';
export 'src/club_store.dart';
export 'src/clubs.dart';
export 'src/source_policy.dart';
export 'src/facts_writing.dart';
export 'src/fetcher.dart';
export 'src/gazetteer.dart';
export 'src/ingest_check.dart';
export 'src/placement.dart';
export 'src/robots.dart';
export 'src/page.dart';
export 'src/ledger.dart';
export 'src/repeater_tables.dart';
export 'src/discovery.dart';
export 'src/render.dart';
export 'src/scan.dart';
export 'src/standard_offsets.dart';
export 'src/table_ingest.dart';

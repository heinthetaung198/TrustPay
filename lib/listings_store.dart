// Re-export: the Firestore-backed store now lives in
// services/listings_store.dart. This file stays so the old import
// path (used by post_listing_screen.dart) keeps working.
// The per-browser localStorage store is gone — listings are shared
// via Firestore now (see backend-schema.md §2.3); nothing migrates.
export 'services/listings_store.dart';

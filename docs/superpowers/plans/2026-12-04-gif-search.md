# GIF search in the emoji picker

Date: 2026-12-04. Covers the TODO item "GIF search in the same picker as emoji
search".

## Provider

Tenor's API stopped on 30 Jun 2026. GIPHY's free key is limited and its
production key is priced. KLIPY is free with the person's own key (100 calls an
hour on a test key), behind `GIFProviding` so another service can be added.

- Search: <https://docs.klipy.com/gifs-api/gifs-search-api>
- Trending: <https://docs.klipy.com/gifs-api/gifs-trending-api>
- Rules: <https://docs.klipy.com/integration-requirements>
- Attribution: <https://docs.klipy.com/attribution> ("Search KLIPY" is the
  required search placeholder)

Not verified: the rate-limit status (assumed 429), production approval for a
personal app, and whether a short-lived paste file counts as keeping a copy.

## Decisions

- Emoji | GIFs switch in the search row, ⌘1 and ⌘2. The query carries over.
- No key, no requests. The Keychain is read only when GIF mode opens.
- Only the query, page, page size, content filter and formats are sent.
- Grid shows `sm` GIFs; `md` is pasted. Memory is bounded.
- Return pastes GIF data plus a temporary file, then restores the clipboard.
- ⌘K: Paste, Copy GIF (⌘C), Copy GIF Link (⇧⌘C).
- Not included: stickers, clips, categories, recents, safe-search setting.

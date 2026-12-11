# Packaged verb-table datasets

Place the generated `en.json`, `de.json`, and `ru.json` files in this
directory. Generate them using the steps in
[the data-source and attribution guide](../../docs/VERB_DATA_SOURCES.md).

The JSON files are build-time generated application data. Do not place the raw
Kaikki.org/Wiktextract dumps or intermediate `.all.json` files here.

Keep both `WIKTIONARY_DATA_NOTICE.md` and `WORD_FREQ_NOTICE.md` alongside the
generated JSON files in every source distribution that includes these datasets.
Each JSON file also carries a source manifest and compact-selection metadata.
The application imports the files offline
and preserves existing user edits. Until the final datasets are generated and
added, the runtime importer safely does nothing for a missing language file.

# Packaged verb-table datasets

Place the generated `en.json`, `de.json`, and `ru.json` files in this
directory. Generate them using the steps in
[the data-source and attribution guide](../../docs/VERB_DATA_SOURCES.md).

The JSON files are build-time generated application data. Do not place the raw
Kaikki.org/Wiktextract dumps or intermediate `.all.json` files here.

Each final file must include the source manifest and attribution/licence
information required by the guide. The application imports the files offline
and preserves existing user edits. Until the final datasets are generated and
added, the runtime importer safely does nothing for a missing language file.

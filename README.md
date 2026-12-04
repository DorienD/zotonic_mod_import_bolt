# zotonic_mod_import_bolt

Import content from a [Bolt CMS](https://boltcms.io) 4 site into Zotonic.

Status: in development. Reading a dump works; importing into Zotonic follows.
Built and tested against Bolt 4.2.6. Bolt 3 uses a different database layout
and is not supported.

## Input

A MySQL dump of the Bolt database, from phpMyAdmin or `mysqldump` (with or
without column lists). MySQL itself is not needed.

Only the content tables are read: `bolt_content`, `bolt_field`,
`bolt_field_translation`, `bolt_taxonomy`, `bolt_taxonomy_content`,
`bolt_relation` and `bolt_media`. All other statements, including the user,
token and log tables, are skipped without collecting their values. A parse
error reports a byte offset, never an excerpt of the dump.

The dump still contains user accounts and password hashes. Keep it out of git
and delete it when the import is done.

## Checking a dump

In `bin/zotonic shell` (end the shell with Ctrl-D, not `q().`):

```erlang
mod_import_bolt:summary("/path/to/bolt.sql").
```

This gives the number of content items per content type, status and locale.
Use `#{ prefix => <<"other_">> }` as a second argument if the Bolt tables have
another prefix.

`mod_import_bolt:read/1,2` returns the records themselves, see
`import_bolt_content` for their format.

## Tests

From the Zotonic umbrella root:

```sh
./rebar3 eunit --module import_bolt_tests
```

The tests use a small, made-up dump.

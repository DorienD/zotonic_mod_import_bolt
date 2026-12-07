%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Import content from a Bolt CMS 3, 4 or 5 database dump.
%% @end

%% Copyright 2026 Dorien
%%
%% Licensed under the Apache License, Version 2.0 (the "License");
%% you may not use this file except in compliance with the License.
%% You may obtain a copy of the License at
%%
%%     http://www.apache.org/licenses/LICENSE-2.0
%%
%% Unless required by applicable law or agreed to in writing, software
%% distributed under the License is distributed on an "AS IS" BASIS,
%% WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
%% See the License for the specific language governing permissions and
%% limitations under the License.

-module(mod_import_bolt).
-moduledoc(#{
    zotonic_keywords => [
        "reference", "integrator", "module", "import_and_migration",
        "structured_data", "parse", "import", "migrate"
    ]
}).
-moduledoc("
Import the content of a Bolt CMS site from its MySQL database dump: items
with all their translations, taxonomy terms, images, videos and the old URLs.
Use it to move a Bolt site to Zotonic, and to run the import again until the
old site is switched off: later imports update what changed in Bolt and keep
what editors changed in Zotonic.

Bolt 4 and 5 (same database layout) and Bolt 3 are supported; the version
is recognised from the tables in the dump. A full migration was done with
Bolt 4.2; Bolt 5.1 and 3.7 dumps read correctly. The dump is the only input;
the old site is only needed for the image files.

## Getting started

Enable `mod_import_bolt` and make a dump of the Bolt database, for example
with `mysqldump` or phpMyAdmin. Only the content tables are read: for Bolt 4
and 5 `bolt_content`, `bolt_field`, `bolt_field_translation`,
`bolt_taxonomy`, `bolt_taxonomy_content`, `bolt_relation` and `bolt_media`;
for Bolt 3 the content type tables, `bolt_field_value`, `bolt_taxonomy` and
`bolt_relations`. User, token and log tables are skipped. Export only these tables when you can: a full dump also
holds Bolt's password hashes and tokens, and uploaded files are stored as
temporary files on the server during the import.

Import from **Admin › Imports › Bolt import**: upload the dump and start the
import. It runs in the background; a message with the results appears when it
is done, and the results are logged. The import log on the panel shows when
the last ten imports started and finished, with their results, and updates
while the page is open. The uploaded file is deleted after the import. Only
one import runs at a time per site.

Or from `bin/zotonic shell`:

```erlang
m_import_bolt:import(\"/path/to/bolt.sql\", #{ timezone => <<\"Europe/Amsterdam\">> },
                     z_acl:sudo(z:c(mysite))).
```

Check a dump first, without changing anything:

```erlang
mod_import_bolt:summary(\"/path/to/bolt.sql\").
```

## Configuration

Options are passed to `m_import_bolt:import/3`; the admin panel asks the site
for them with the `#import_bolt_options{}` notification. See
`import_bolt_map:options/1` for the options and their defaults: the timezone
of Bolt's dates, the default locale, content type to category, the URL of
Bolt's `files` folder for images, the singular slugs for the old URLs and
more.

Sites map their own content types and fields with the notifications in
`include/mod_import_bolt.hrl`: `#import_bolt_resource{}` (name and category
of an item, or skip), `#import_bolt_taxonomy{}` (resource of a taxonomy
term) and `#import_bolt_props{}` (properties, edges and media of an item).
Without them every item becomes a `text` resource named
`bolt_<contenttype>_<id>` with its title, summary, body, dates and
publication status.

## Behavior

- Running the import again updates what changed in Bolt and adds new items.
  Properties an editor changed in Zotonic are kept: the import remembers a
  hash of every value it saved (`import_bolt_hashes`).
- Items deleted in Zotonic are not imported again, unless `reimport_deleted`
  is set (in the admin: *Import items again that were deleted*).
- Resources that another module installed are only updated when the site
  mapping asks for it (`update_existing`).
- Edges are added, never removed.
- Images are downloaded from Bolt's `files` folder and must be images;
  YouTube and Vimeo videos become embeds. The GPS position of photos is
  removed.
- Old Bolt paths are written to `alternative_uris`; enable
  `mod_alternative_uris` to redirect them. Bolt's `/page/<slug>` needs a
  `page` dispatch rule that only accepts numeric ids, see the README.
- Texts go through Zotonic's escaping and HTML sanitizer. Resource names are
  binaries; no atoms are made from the dump.

## Permissions

Importing needs `use` permission on `mod_import_bolt` (administrators).
`m_import_bolt:import/3` and the admin panel check it. The functions in
this module that only read a dump (`read/1,2`, `summary/1,2`) do not check
permissions and change nothing.
").
-author("Dorien").

-mod_title("Bolt import").
-mod_description("Import content from a Bolt CMS 3, 4 or 5 database dump.").
-mod_author("Dorien").
-mod_prio(500).

-export([
    event/2,
    is_import_running/1,
    options/1,
    read/1,
    read/2,
    summary/1,
    summary/2
]).

-include_lib("zotonic_core/include/zotonic.hrl").
-include_lib("zotonic_mod_wires/include/mod_wires.hrl").
-include("../include/mod_import_bolt.hrl").

% Name of the running admin import, one per site.
-define(IMPORT_PROC, mod_import_bolt_import).

%% @doc Start an import from the admin panel (`_admin_import_tools.tpl').
%% The import runs in a separate process, which keeps the uploaded file until
%% the import is done.
-spec event(Event, Context) -> Context
    when
        Event :: #submit{},
        Context :: z:context().
event(#submit{ message = {bolt_upload, []} }, Context) ->
    case z_acl:is_allowed(use, ?MODULE, Context) of
        true ->
            case z_context:get_q(<<"upload_file">>, Context) of
                #upload{ tmpfile = TmpFile } = Upload when TmpFile =/= undefined ->
                    IsReimport = z_convert:to_bool(z_context:get_q(<<"reimport_deleted">>, Context)),
                    start_import(Upload, IsReimport, Context);
                _ ->
                    z_render:growl_error(?__("Choose a Bolt database dump to import.", Context), Context)
            end;
        false ->
            z_render:growl_error(?__("You are not allowed to import.", Context), Context)
    end.

%% @doc Check if an admin import is running.
-spec is_import_running(Context) -> boolean()
    when
        Context :: z:context().
is_import_running(Context) ->
    is_pid(z_proc:whereis(?IMPORT_PROC, Context)).

%% @doc The import options of the site (`#import_bolt_options{}'), or no
%% options.
-spec options(Context) -> map()
    when
        Context :: z:context().
options(Context) ->
    case z_notifier:first(#import_bolt_options{}, Context) of
        {ok, Options} when is_map(Options) -> Options;
        _ -> #{}
    end.

%% @doc Read the content of a Bolt dump file, using the table prefix `bolt_'.
-spec read(Filename) -> {ok, Data} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Data :: import_bolt_content:data(),
        Reason :: term().
read(Filename) ->
    read(Filename, #{}).

%% @doc Read the content of a Bolt 3, 4 or 5 dump file. Options: `prefix',
%% the table prefix (default `<<"bolt_">>'), and `locale', the locale of
%% Bolt 3 values (default `<<"en">>'; Bolt 4 and 5 store their own).
-spec read(Filename, Options) -> {ok, Data} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Options :: #{ prefix => binary(), locale => binary() },
        Data :: import_bolt_content:data(),
        Reason :: term().
read(Filename, Options) ->
    case import_bolt_dump:parse_file(Filename, maps:with([ prefix ], Options)) of
        {ok, Tables} -> {ok, import_bolt_content:from_tables(Tables, maps:with([ locale ], Options))};
        {error, _} = Error -> Error
    end.

%% @doc Counts per content type, status and locale of a Bolt dump file.
-spec summary(Filename) -> {ok, Summary} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Summary :: map(),
        Reason :: term().
summary(Filename) ->
    summary(Filename, #{}).

%% @doc Counts per content type, status and locale of a Bolt dump file.
-spec summary(Filename, Options) -> {ok, Summary} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Options :: #{ prefix => binary(), locale => binary() },
        Summary :: map(),
        Reason :: term().
summary(Filename, Options) ->
    case read(Filename, Options) of
        {ok, Data} -> {ok, import_bolt_content:summary(Data)};
        {error, _} = Error -> Error
    end.


%% Admin import

%% The import process registers itself, so a second import is refused, and
%% attaches to the uploaded file before the request ends. The upload's own
%% process can be the long-lived websocket connection of the admin page, so
%% the import deletes the file itself when it is done.
start_import(#upload{ tmpfile = TmpFile, tmpmonitor = TmpMonitor, filename = Filename }, IsReimport, Context) ->
    Self = self(),
    Ref = make_ref(),
    AsyncContext = z_context:prune_for_async(Context),
    Options = (options(Context))#{ reimport_deleted => IsReimport },
    z_proc:spawn_md(
        fun() ->
            case z_proc:register(?IMPORT_PROC, self(), AsyncContext) of
                ok ->
                    attach(TmpMonitor),
                    Self ! {Ref, started},
                    try
                        run_import(TmpFile, Filename, Options, AsyncContext)
                    after
                        _ = file:delete(TmpFile)
                    end;
                {error, duplicate} ->
                    Self ! {Ref, running}
            end
        end),
    Status = receive
        {Ref, S} -> S
    after 10000 ->
        not_started
    end,
    case Status of
        started -> z_render:growl(status_text(started, Context), Context);
        _ -> z_render:growl_error(status_text(Status, Context), Context)
    end.

% Texts in separate clauses: the .pot scanner does not look inside
% receive and try expressions.
status_text(started, Context) ->
    ?__("The Bolt import has started. Its progress is shown in the import log.", Context);
status_text(running, Context) ->
    ?__("A Bolt import is already running. Try again when it is done.", Context);
status_text(not_started, Context) ->
    ?__("The Bolt import could not be started.", Context).

attach(Pid) when is_pid(Pid) -> z_tempfile:monitored_attach(Pid);
attach(_) -> ok.

run_import(TmpFile, Filename, Options, Context) ->
    ?LOG_INFO(#{
        in => zotonic_mod_import_bolt,
        text => <<"Bolt import started from the admin">>,
        result => ok,
        file => Filename,
        user_id => z_acl:user(Context)
    }),
    import_bolt_log:started(Filename, z_acl:user(Context), Context),
    {Status, Text} = try m_import_bolt:import(TmpFile, Options, Context) of
        {ok, Report} ->
            {done, report_text(Report, Context)};
        {error, Reason} ->
            ?LOG_ERROR(#{
                in => zotonic_mod_import_bolt,
                text => <<"Bolt import failed">>,
                result => error,
                reason => Reason,
                file => Filename
            }),
            {error, error_text(Reason, Context)}
    catch
        Class:Error:Stack ->
            ?LOG_ERROR(#{
                in => zotonic_mod_import_bolt,
                text => <<"Bolt import crashed">>,
                result => Class,
                reason => Error,
                stack => Stack,
                file => Filename
            }),
            {error, error_text(crashed, Context)}
    end,
    import_bolt_log:finished(Status, Text, Context),
    z_notifier:first(#page_actions{ actions = [ growl(Status, Text) ] }, Context).

growl(done, Text) -> {growl, [ {text, Text}, {stay, true} ]};
growl(error, Text) -> {growl, [ {text, Text}, {type, error}, {stay, true} ]}.

report_text(Report, Context) ->
    #{
        created := Created,
        updated := Updated,
        unchanged := Unchanged,
        skipped_deleted := Deleted,
        skipped_error := Errors,
        media := #{ fetched := Fetched, failed := Failed } = Media
    } = Report,
    Counts = [
        {?__("created", Context), Created},
        {?__("updated", Context), length(Updated)},
        {?__("unchanged", Context), Unchanged},
        {?__("deleted in Zotonic, not imported", Context), length(Deleted)},
        {?__("errors", Context), length(Errors)},
        {?__("media downloaded", Context), Fetched},
        {?__("media failed", Context), length(Failed)},
        {?__("media skipped, the next import tries again", Context), length(maps:get(not_fetched, Media, []))}
    ],
    iolist_to_binary([
        ?__("The Bolt import is done.", Context), " ",
        lists:join(", ", [ [ integer_to_binary(N), " ", Label ] || {Label, N} <- Counts ]),
        "."
    ]).

error_text(eacces, Context) ->
    ?__("You are not allowed to import.", Context);
error_text(crashed, Context) ->
    ?__("The Bolt import stopped with an error. See the log for details.", Context);
error_text(no_content, Context) ->
    ?__("This file has no Bolt content. Choose a database dump of a Bolt site.", Context);
error_text({parse_error, _, _}, Context) ->
    ?__("This file is not a Bolt database dump that can be read.", Context);
error_text(_Reason, Context) ->
    ?__("The Bolt import failed. See the log for details.", Context).

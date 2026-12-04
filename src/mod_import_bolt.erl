%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Import content from a Bolt CMS 4 database dump.
%%
%% Reads the content tables of a MySQL dump of a Bolt 4 site. The user, token
%% and log tables are skipped. Sites map their own Bolt content types and
%% fields onto Zotonic categories and properties.
%%
%% Check a dump from `bin/zotonic shell':
%%
%% ```
%% mod_import_bolt:summary("/path/to/bolt.sql").
%% '''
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

-mod_title("Bolt import").
-mod_description("Import content from a Bolt CMS 4 database dump.").
-mod_author("Dorien").
-mod_prio(500).

-export([
    read/1,
    read/2,
    summary/1,
    summary/2
]).

%% @doc Read the content of a Bolt dump file, using the table prefix `bolt_'.
-spec read(Filename) -> {ok, Data} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Data :: import_bolt_content:data(),
        Reason :: term().
read(Filename) ->
    read(Filename, #{}).

%% @doc Read the content of a Bolt dump file. See `import_bolt_dump:parse/2'
%% for the options.
-spec read(Filename, Options) -> {ok, Data} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Options :: import_bolt_dump:options(),
        Data :: import_bolt_content:data(),
        Reason :: term().
read(Filename, Options) ->
    case import_bolt_dump:parse_file(Filename, Options) of
        {ok, Tables} -> {ok, import_bolt_content:from_tables(Tables)};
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
        Options :: import_bolt_dump:options(),
        Summary :: map(),
        Reason :: term().
summary(Filename, Options) ->
    case read(Filename, Options) of
        {ok, Data} -> {ok, import_bolt_content:summary(Data)};
        {error, _} = Error -> Error
    end.

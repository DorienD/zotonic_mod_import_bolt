%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Read the content tables from a MySQL dump of a Bolt CMS 3, 4 or 5
%% database.
%%
%% The dump is scanned statement by statement. Only `INSERT' statements for the
%% Bolt content tables are parsed into rows; every other statement, including
%% those of the user, token and log tables, is skipped without collecting its
%% values. Works with dumps from phpMyAdmin and from mysqldump (with or without
%% column lists in the `INSERT' statements).
%%
%% Content tables are:
%%
%% <ul>
%%   <li>Bolt 4 and 5: `content', `field', `field_translation', `taxonomy',
%%       `taxonomy_content', `relation' and `media'.</li>
%%   <li>Bolt 3: one table per content type, recognised by its columns (see
%%       `is_bolt3_content/1'), and `field_value', `taxonomy' and
%%       `relations'.</li>
%% </ul>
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

-module(import_bolt_dump).

-export([
    parse_file/1,
    parse_file/2,
    parse/1,
    parse/2,
    content_tables/0,
    is_bolt3_content/1
]).

-export_type([
    tables/0,
    table/0,
    row/0,
    value/0,
    options/0
]).

%% Bolt content tables, without the table prefix.
-define(CONTENT_TABLES, [
    <<"content">>,
    <<"field">>,
    <<"field_translation">>,
    <<"taxonomy">>,
    <<"taxonomy_content">>,
    <<"relation">>,
    <<"media">>
]).

%% Bolt 3 tables besides the content type tables, without the prefix.
-define(BOLT3_TABLES, [
    <<"field_value">>,
    <<"relations">>
]).

%% Columns that every Bolt 3 content type table has.
-define(BOLT3_CONTENT_COLUMNS, [
    <<"id">>, <<"slug">>, <<"datecreated">>, <<"datechanged">>,
    <<"datepublish">>, <<"status">>
]).

-define(DEFAULT_PREFIX, <<"bolt_">>).

-define(is_space(C), (C =:= $\s orelse C =:= $\n orelse C =:= $\r orelse C =:= $\t)).

-type value() :: binary() | integer() | float() | undefined.
-type row() :: #{ binary() => value() }.
-type table() :: binary() | {content_type, binary()}.
-type tables() :: #{ table() => [ row() ] }.
-type options() :: #{ prefix => binary() }.

-record(state, {
    prefix :: binary(),
    columns = #{} :: #{ binary() => [ binary() ] },
    rows = #{} :: #{ table() => [ [ row() ] ] }
}).


%% @doc Read the content tables from a dump file, using the default table
%% prefix `bolt_'.
-spec parse_file(Filename) -> {ok, Tables} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Tables :: tables(),
        Reason :: term().
parse_file(Filename) ->
    parse_file(Filename, #{}).

%% @doc Read the content tables from a dump file. The option `prefix' sets
%% the Bolt table prefix (default `bolt_').
-spec parse_file(Filename, Options) -> {ok, Tables} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Options :: options(),
        Tables :: tables(),
        Reason :: term().
parse_file(Filename, Options) ->
    case file:read_file(Filename) of
        {ok, Dump} -> parse(Dump, Options);
        {error, _} = Error -> Error
    end.

%% @doc Read the content tables from a dump.
-spec parse(Dump) -> {ok, Tables} | {error, Reason}
    when
        Dump :: binary(),
        Tables :: tables(),
        Reason :: term().
parse(Dump) ->
    parse(Dump, #{}).

%% @doc Read the content tables from a dump. The result has a list of rows for
%% every content table, keyed by the table name without prefix, for example
%% `<<"field_translation">>'. The Bolt 4 tables are always present (maybe
%% empty); Bolt 3 content type tables are keyed `{content_type, Name}'.
%% Rows are maps from column name to value; `NULL' becomes `undefined'. A parse error gives the byte offset in the dump, not
%% an excerpt, so data from skipped tables never ends up in logs.
-spec parse(Dump, Options) -> {ok, Tables} | {error, Reason}
    when
        Dump :: binary(),
        Options :: options(),
        Tables :: tables(),
        Reason :: {parse_error, term(), {offset, non_neg_integer()}}.
parse(Dump, Options) when is_binary(Dump) ->
    Prefix = maps:get(prefix, Options, ?DEFAULT_PREFIX),
    try
        #state{ rows = Rows } = statements(Dump, #state{ prefix = Prefix }),
        Empty = maps:from_list([ {T, []} || T <- ?CONTENT_TABLES ]),
        {ok, maps:merge(Empty, maps:map(fun(_T, Batches) -> lists:append(lists:reverse(Batches)) end, Rows))}
    catch
        throw:{parse_error, Reason, Rest} ->
            {error, {parse_error, Reason, {offset, byte_size(Dump) - byte_size(Rest)}}}
    end.

%% @doc The Bolt 4 content tables that are read, without table prefix.
-spec content_tables() -> [ binary() ].
content_tables() ->
    ?CONTENT_TABLES.

%% @doc A Bolt 3 content type table has the columns `id', `slug',
%% `datecreated', `datechanged', `datepublish' and `status'. Bolt's own
%% tables (users, tokens, logs) do not.
-spec is_bolt3_content(Columns) -> boolean()
    when
        Columns :: [ binary() ].
is_bolt3_content(Columns) ->
    lists:all(fun(C) -> lists:member(C, Columns) end, ?BOLT3_CONTENT_COLUMNS).

%% The key of a table in the result, or `skip'. Tables without the prefix
%% are skipped.
table_key(Table, Columns, Prefix) ->
    PrefixSize = byte_size(Prefix),
    case Table of
        <<Prefix:PrefixSize/binary, Name/binary>> ->
            case lists:member(Name, ?CONTENT_TABLES) orelse lists:member(Name, ?BOLT3_TABLES) of
                true ->
                    Name;
                false ->
                    case Columns =/= undefined andalso is_bolt3_content(Columns) of
                        true -> {content_type, Name};
                        false -> skip
                    end
            end;
        _ ->
            skip
    end.


%% Statements

statements(<<>>, State) ->
    State;
statements(<<C, Rest/binary>>, State) when ?is_space(C); C =:= $; ->
    statements(Rest, State);
statements(<<"--", Rest/binary>>, State) ->
    statements(skip_line(Rest), State);
statements(<<"#", Rest/binary>>, State) ->
    statements(skip_line(Rest), State);
statements(<<"/*", Rest/binary>>, State) ->
    statements(skip_block_comment(Rest), State);
statements(<<"INSERT INTO ", Rest/binary>>, State) ->
    insert(Rest, State);
statements(<<"INSERT IGNORE INTO ", Rest/binary>>, State) ->
    insert(Rest, State);
statements(<<"CREATE TABLE IF NOT EXISTS ", Rest/binary>>, State) ->
    create_table(Rest, State);
statements(<<"CREATE TABLE ", Rest/binary>>, State) ->
    create_table(Rest, State);
statements(Dump, State) ->
    statements(skip_statement(Dump), State).

%% Remember the column names of every table with the prefix: to recognise
%% Bolt 3 content type tables, and for INSERT statements without a column
%% list (the mysqldump default).
create_table(Dump, #state{ prefix = Prefix, columns = Columns } = State) ->
    {Table, Rest} = identifier(Dump),
    Rest1 = skip_statement(Rest),
    PrefixSize = byte_size(Prefix),
    case Table of
        <<Prefix:PrefixSize/binary, _/binary>> ->
            Statement = binary:part(Rest, 0, byte_size(Rest) - byte_size(Rest1)),
            Cols = column_definitions(Statement),
            statements(Rest1, State#state{ columns = Columns#{ Table => Cols } });
        _ ->
            statements(Rest1, State)
    end.

%% Column definitions are the lines starting with a quoted identifier; keys and
%% constraints start with a keyword.
column_definitions(Statement) ->
    Lines = binary:split(Statement, <<"\n">>, [global]),
    lists:filtermap(
        fun(Line) ->
            case string:trim(Line, leading) of
                <<"`", _/binary>> = Def ->
                    {Name, _} = identifier(Def),
                    {true, Name};
                _ ->
                    false
            end
        end,
        Lines).

%% The columns come from the INSERT's column list or else from the CREATE
%% TABLE. The table is only parsed when it is a content table.
insert(Dump, #state{ prefix = Prefix, columns = Columns } = State) ->
    {Table, Rest} = identifier(Dump),
    Rest0 = skip_space(Rest),
    {Cols, Rest1} = case Rest0 of
        <<"(", ColList/binary>> -> identifier_list(ColList, []);
        _ -> {maps:get(Table, Columns, undefined), Rest0}
    end,
    case table_key(Table, Cols, Prefix) of
        skip ->
            statements(skip_statement(Rest1), State);
        _Key when Cols =:= undefined ->
            throw({parse_error, no_columns, Rest1});
        Key ->
            Rest2 = keyword(<<"VALUES">>, skip_space(Rest1)),
            {Rows, Rest3} = rows(Rest2, Cols, []),
            statements(Rest3, add_rows(Key, Rows, State))
    end.

identifier_list(Dump, Acc) ->
    {Name, Rest} = identifier(skip_space(Dump)),
    case skip_space(Rest) of
        <<",", Rest1/binary>> -> identifier_list(Rest1, [ Name | Acc ]);
        <<")", Rest1/binary>> -> {lists:reverse([ Name | Acc ]), Rest1};
        Other -> throw({parse_error, column_list, Other})
    end.

add_rows(Table, Rows, #state{ rows = AllRows } = State) ->
    Batches = maps:get(Table, AllRows, []),
    State#state{ rows = AllRows#{ Table => [ Rows | Batches ] } }.


%% Rows and values

rows(Dump, Cols, Acc) ->
    case skip_space(Dump) of
        <<"(", Rest/binary>> ->
            {Values, Rest1} = values(Rest, []),
            Row = row(Cols, Values, Rest),
            case skip_space(Rest1) of
                <<",", Rest2/binary>> -> rows(Rest2, Cols, [ Row | Acc ]);
                <<";", Rest2/binary>> -> {lists:reverse([ Row | Acc ]), Rest2};
                <<>> -> {lists:reverse([ Row | Acc ]), <<>>};
                Other -> throw({parse_error, row_separator, Other})
            end;
        Other ->
            throw({parse_error, row, Other})
    end.

row(Cols, Values, _Dump) when length(Cols) =:= length(Values) ->
    maps:from_list(lists:zip(Cols, Values));
row(_Cols, _Values, Dump) ->
    throw({parse_error, column_count, Dump}).

values(Dump, Acc) ->
    {Value, Rest} = value(skip_space(Dump)),
    case skip_space(Rest) of
        <<",", Rest1/binary>> -> values(Rest1, [ Value | Acc ]);
        <<")", Rest1/binary>> -> {lists:reverse([ Value | Acc ]), Rest1};
        Other -> throw({parse_error, value_separator, Other})
    end.

value(<<"'", Rest/binary>>) ->
    string(Rest, []);
value(<<"NULL", Rest/binary>>) ->
    {undefined, Rest};
value(Dump) ->
    case binary:match(Dump, [ <<",">>, <<")">> ]) of
        {Pos, _} ->
            <<Token:Pos/binary, Rest/binary>> = Dump,
            {number(string:trim(Token)), Rest};
        nomatch ->
            throw({parse_error, value, Dump})
    end.

%% Integers and decimals. Anything else (such as hex literals) is kept as
%% the literal text.
number(Token) ->
    try
        binary_to_integer(Token)
    catch
        error:badarg ->
            try binary_to_float(Token)
            catch error:badarg -> Token
            end
    end.

%% A single-quoted string with MySQL backslash escapes and doubled quotes.
string(Dump, Acc) ->
    case binary:match(Dump, [ <<"\\">>, <<"'">> ]) of
        {Pos, 1} ->
            case Dump of
                <<Part:Pos/binary, "\\", E, Rest/binary>> ->
                    string(Rest, [ unescape(E), Part | Acc ]);
                <<Part:Pos/binary, "''", Rest/binary>> ->
                    string(Rest, [ $', Part | Acc ]);
                <<Part:Pos/binary, "'", Rest/binary>> ->
                    {iolist_to_binary(lists:reverse([ Part | Acc ])), Rest};
                _ ->
                    throw({parse_error, string, Dump})
            end;
        nomatch ->
            throw({parse_error, unterminated_string, Dump})
    end.

unescape($0) -> 0;
unescape($n) -> $\n;
unescape($r) -> $\r;
unescape($t) -> $\t;
unescape($b) -> $\b;
unescape($Z) -> 26;
unescape(C) -> C.


%% Skipping

%% Skip to after the `;' that ends the statement, ignoring `;' in quoted
%% strings and identifiers.
skip_statement(Dump) ->
    case binary:match(Dump, [ <<";">>, <<"'">>, <<"\"">>, <<"`">> ]) of
        {Pos, 1} ->
            <<_:Pos/binary, C, Rest/binary>> = Dump,
            case C of
                $; -> Rest;
                Quote -> skip_statement(skip_quoted(Rest, Quote))
            end;
        nomatch ->
            <<>>
    end.

skip_quoted(Dump, Quote) ->
    case binary:match(Dump, [ <<"\\">>, <<Quote>> ]) of
        {Pos, 1} ->
            case Dump of
                <<_:Pos/binary, "\\", _, Rest/binary>> -> skip_quoted(Rest, Quote);
                <<_:Pos/binary, Quote, Quote, Rest/binary>> -> skip_quoted(Rest, Quote);
                <<_:Pos/binary, Quote, Rest/binary>> -> Rest;
                _ -> throw({parse_error, unterminated_string, Dump})
            end;
        nomatch ->
            throw({parse_error, unterminated_string, Dump})
    end.

skip_line(Dump) ->
    case binary:split(Dump, <<"\n">>) of
        [ _, Rest ] -> Rest;
        [ _ ] -> <<>>
    end.

skip_block_comment(Dump) ->
    case binary:split(Dump, <<"*/">>) of
        [ _, Rest ] -> Rest;
        [ _ ] -> throw({parse_error, unterminated_comment, Dump})
    end.

skip_space(<<C, Rest/binary>>) when ?is_space(C) -> skip_space(Rest);
skip_space(Dump) -> Dump.


%% Tokens

identifier(<<"`", Rest/binary>> = Dump) ->
    case binary:split(Rest, <<"`">>) of
        [ Name, Rest1 ] -> {Name, Rest1};
        [ _ ] -> throw({parse_error, identifier, Dump})
    end;
identifier(Dump) ->
    throw({parse_error, identifier, Dump}).

keyword(Keyword, Dump) ->
    Len = byte_size(Keyword),
    case Dump of
        <<Keyword:Len/binary, Rest/binary>> -> Rest;
        _ -> throw({parse_error, {expected, Keyword}, Dump})
    end.


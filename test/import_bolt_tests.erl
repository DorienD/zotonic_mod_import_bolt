%% @doc Tests for reading a Bolt dump, with a small made-up dump.
-module(import_bolt_tests).

-include_lib("eunit/include/eunit.hrl").

%% A made-up phpMyAdmin-style dump. The user and log tables contain text
%% that looks like SQL, which must not end up in the content.
dump() ->
    <<"-- phpMyAdmin SQL Dump\n"
      "-- Lotte's test dump\n"
      "SET SQL_MODE = \"NO_AUTO_VALUE_ON_ZERO\";\n"
      "/*!40101 SET NAMES utf8mb4 */;\n"
      "\n"
      "CREATE TABLE `bolt_content` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `author_id` int(11) DEFAULT NULL,\n"
      "  `content_type` varchar(191) NOT NULL,\n"
      "  `status` varchar(191) NOT NULL,\n"
      "  `created_at` datetime NOT NULL,\n"
      "  `modified_at` datetime DEFAULT NULL,\n"
      "  `published_at` datetime DEFAULT NULL,\n"
      "  `depublished_at` datetime DEFAULT NULL\n"
      ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;\n"
      "\n"
      "INSERT INTO `bolt_content` (`id`, `author_id`, `content_type`, `status`, `created_at`, `modified_at`, `published_at`, `depublished_at`) VALUES\n"
      "(2, 1, 'reviews', 'published', '2021-03-21 17:33:25', '2022-01-08 16:55:14', '2021-03-21 17:33:25', NULL),\n"
      "(1, 1, 'lists', 'draft', '2021-03-20 10:00:00', NULL, NULL, '0000-00-00 00:00:00');\n"
      "\n"
      "CREATE TABLE `bolt_field` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `content_id` int(11) NOT NULL,\n"
      "  `parent_id` int(11) DEFAULT NULL,\n"
      "  `name` varchar(191) NOT NULL,\n"
      "  `sortorder` int(11) NOT NULL,\n"
      "  `version` int(11) DEFAULT NULL,\n"
      "  `type` varchar(191) NOT NULL\n"
      ");\n"
      "\n"
      "INSERT INTO `bolt_field` (`id`, `content_id`, `parent_id`, `name`, `sortorder`, `version`, `type`) VALUES\n"
      "(10, 2, NULL, 'title', 0, NULL, 'text'),\n"
      "(11, 2, NULL, 'gameplay', 0, NULL, 'redactor'),\n"
      "(12, 2, NULL, 'rating', 0, NULL, 'number'),\n"
      "(20, 1, NULL, 'list', 0, NULL, 'collection'),\n"
      "(22, 1, 20, 'item', 2, NULL, 'select'),\n"
      "(21, 1, 20, 'item', 1, NULL, 'set'),\n"
      "(23, 1, 21, 'link', 0, NULL, 'text');\n"
      "\n"
      "CREATE TABLE `bolt_field_translation` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `translatable_id` int(11) DEFAULT NULL,\n"
      "  `value` longtext NOT NULL COMMENT '(DC2Type:json); really',\n"
      "  `locale` varchar(5) NOT NULL\n"
      ");\n"
      "\n"
      "INSERT INTO `bolt_field_translation` (`id`, `translatable_id`, `value`, `locale`) VALUES\n"
      "(1, 10, '[\\\"It\\'s a game\\\"]', 'en'),\n"
      "(2, 10, '[\\\"Het is een spel; echt\\\"]', 'nl'),\n"
      "(3, 11, '[\\\"<p>Line\\\\none<\\\\/p>\\\"]', 'en'),\n"
      "(4, 12, '[\\\"75\\\"]', 'en'),\n"
      "(5, 22, '[2]', 'en'),\n"
      "(6, 23, 'not json ''quoted''', 'en'),\n"
      "(7, 99, '[\\\"orphan\\\"]', 'en');\n"
      "\n"
      "INSERT INTO `bolt_user` (`id`, `username`, `password`) VALUES\n"
      "(1, 'lotte', 'secret;\\'); INSERT INTO `bolt_content` VALUES (666, 1, \\'pages\\');');\n"
      "\n"
      "INSERT INTO `bolt_log` (`id`, `message`) VALUES\n"
      "(1, 'Logged in \"admin\"; `quoted`');\n"
      "\n"
      "INSERT INTO `bolt_taxonomy` (`id`, `type`, `slug`, `name`, `sortorder`) VALUES\n"
      "(1, 'categories', 'family-games', 'Family', 0),\n"
      "(2, 'categories', 'card-games', 'Card games', 0);\n"
      "\n"
      "INSERT INTO `bolt_taxonomy_content` (`taxonomy_id`, `content_id`) VALUES\n"
      "(2, 2),\n"
      "(1, 2);\n"
      "\n"
      "CREATE TABLE `bolt_relation` (\n"
      "  `id` int(11) NOT NULL,\n"
      "  `from_content_id` int(11) NOT NULL,\n"
      "  `to_content_id` int(11) NOT NULL,\n"
      "  `position` int(11) NOT NULL\n"
      ");\n"
      "\n"
      "INSERT INTO `bolt_relation` VALUES (1, 1, 2, 1), (2, 1, 9, 0);\n"
      "\n"
      "INSERT INTO `bolt_media` (`id`, `path`, `filename`, `width`, `crop_zoom`, `created_at`, `modified_at`) VALUES\n"
      "(5, 'reviews/2021/03', 'photo.jpg', 1200, 1.5, '2021-03-21 17:33:25', '2021-03-21 17:33:25');\n"
      "\n"
      "COMMIT;\n">>.

parse_tables_test() ->
    {ok, Tables} = import_bolt_dump:parse(dump()),
    ?assertEqual(lists:sort(import_bolt_dump:content_tables()), lists:sort(maps:keys(Tables))),
    Counts = maps:map(fun(_, Rows) -> length(Rows) end, Tables),
    ?assertEqual(#{
        <<"content">> => 2,
        <<"field">> => 7,
        <<"field_translation">> => 7,
        <<"taxonomy">> => 2,
        <<"taxonomy_content">> => 2,
        <<"relation">> => 2,
        <<"media">> => 1
    }, Counts).

skips_other_tables_test() ->
    {ok, Tables} = import_bolt_dump:parse(dump()),
    Ids = [ maps:get(<<"id">>, R) || R <- maps:get(<<"content">>, Tables) ],
    ?assertEqual([ 2, 1 ], Ids),
    AllValues = [ V || Rows <- maps:values(Tables), R <- Rows, V <- maps:values(R), is_binary(V) ],
    ?assertEqual([], [ V || V <- AllValues, binary:match(V, [ <<"secret">>, <<"admin">> ]) =/= nomatch ]).

values_test() ->
    {ok, #{ <<"field_translation">> := Tr, <<"media">> := [ Media ] }} = import_bolt_dump:parse(dump()),
    Values = maps:from_list([ {maps:get(<<"id">>, R), maps:get(<<"value">>, R)} || R <- Tr ]),
    ?assertEqual(<<"[\"It's a game\"]">>, maps:get(1, Values)),
    ?assertEqual(<<"[\"<p>Line\\none<\\/p>\"]">>, maps:get(3, Values)),
    ?assertEqual(<<"not json 'quoted'">>, maps:get(6, Values)),
    ?assertEqual(1200, maps:get(<<"width">>, Media)),
    ?assertEqual(1.5, maps:get(<<"crop_zoom">>, Media)).

columns_from_create_table_test() ->
    {ok, #{ <<"relation">> := Relations }} = import_bolt_dump:parse(dump()),
    ?assertEqual(
        [ #{ <<"id">> => 1, <<"from_content_id">> => 1, <<"to_content_id">> => 2, <<"position">> => 1 },
          #{ <<"id">> => 2, <<"from_content_id">> => 1, <<"to_content_id">> => 9, <<"position">> => 0 } ],
        Relations).

prefix_test() ->
    Dump = binary:replace(dump(), <<"`bolt_">>, <<"`site_">>, [ global ]),
    {ok, #{ <<"content">> := Content }} = import_bolt_dump:parse(Dump, #{ prefix => <<"site_">> }),
    ?assertEqual(2, length(Content)),
    {ok, #{ <<"content">> := [] }} = import_bolt_dump:parse(Dump).

parse_error_test() ->
    Broken = <<"INSERT INTO `bolt_content` (`id`, `status`) VALUES\n(1, 'published', 'extra');\n">>,
    ?assertMatch({error, {parse_error, column_count, {offset, _}}}, import_bolt_dump:parse(Broken)),
    Unterminated = <<"INSERT INTO `bolt_user` (`id`, `password`) VALUES (1, 'secret);\n">>,
    ?assertMatch({error, {parse_error, unterminated_string, {offset, _}}}, import_bolt_dump:parse(Unterminated)).

content_test() ->
    {ok, Tables} = import_bolt_dump:parse(dump()),
    #{ content := [ List, Review ], taxonomies := Taxonomies, media := [ Media ] } =
        import_bolt_content:from_tables(Tables),
    % Content, sorted by id, with dates
    ?assertMatch(#{ id := 1, content_type := <<"lists">>, status := <<"draft">>,
                    modified_at := undefined, depublished_at := undefined }, List),
    ?assertMatch(#{ id := 2, published_at := {{2021, 3, 21}, {17, 33, 25}} }, Review),
    % Values per locale, JSON decoded; text that is not JSON is kept
    #{ fields := #{ <<"title">> := Title, <<"rating">> := Rating } } = Review,
    ?assertEqual(#{ <<"en">> => [ <<"It's a game">> ], <<"nl">> => [ <<"Het is een spel; echt">> ] },
                 maps:get(values, Title)),
    ?assertEqual(#{ <<"en">> => [ <<"75">> ] }, maps:get(values, Rating)),
    % Collection children in Bolt's order, nested sets
    #{ fields := #{ <<"list">> := #{ type := <<"collection">>, children := [ Set, Select ] } } } = List,
    ?assertMatch(#{ id := 21, type := <<"set">>,
                    children := [ #{ name := <<"link">>, values := #{ <<"en">> := <<"not json 'quoted'">> } } ] }, Set),
    ?assertMatch(#{ id := 22, values := #{ <<"en">> := [ 2 ] }, children := [] }, Select),
    ?assertEqual([ <<"list">> ], maps:keys(maps:get(fields, List))),
    % Taxonomies and relations
    ?assertEqual([ <<"card-games">>, <<"family-games">> ], [ S || #{ slug := S } <- maps:get(taxonomies, Review) ]),
    ?assertEqual([ 9, 2 ], maps:get(relations, List)),
    ?assertEqual(2, length(Taxonomies)),
    ?assertMatch(#{ id := 5, filename := <<"photo.jpg">>, title := undefined,
                    created_at := {{2021, 3, 21}, _} }, Media).

summary_test() ->
    {ok, Tables} = import_bolt_dump:parse(dump()),
    Summary = import_bolt_content:summary(import_bolt_content:from_tables(Tables)),
    ?assertEqual(#{
        version => 4,
        content => 2,
        content_types => #{ <<"lists">> => 1, <<"reviews">> => 1 },
        statuses => #{ <<"draft">> => 1, <<"published">> => 1 },
        fields => 7,
        locales => #{ <<"en">> => 5, <<"nl">> => 1 },
        taxonomy_types => #{ <<"categories">> => 2 },
        relations => 2,
        media => 1
    }, Summary).

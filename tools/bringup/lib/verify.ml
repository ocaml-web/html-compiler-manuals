open Soup

let ( // ) = Filename.concat

let local_target page url =
  if not (Url.is_local url) then None
  else
    let file, fragment = Url.split url in
    let file = Url.decode_percent file in
    let path = if file = "" then page else Filename.concat (Filename.dirname page) file in
    Some (path, Option.map Url.decode_percent fragment)

let anchors_in file = Html.anchors (Soup.parse (Fs.read_file file))

let anchor_cache : (string, string list) Hashtbl.t = Hashtbl.create 256

let cached_anchors file =
  match Hashtbl.find_opt anchor_cache file with
  | Some anchors -> anchors
  | None ->
      let anchors = anchors_in file in
      Hashtbl.add anchor_cache file anchors;
      anchors

let check_reference errors page attr value =
  match local_target page value with
  | None -> ()
  | Some (path, fragment) ->
      if not (Sys.file_exists path) then
        errors := (Printf.sprintf "%s: missing %s target %s" page attr value) :: !errors
      else match fragment with
        | None | Some "" -> ()
        | Some fragment when Filename.check_suffix path ".html" ->
            let anchors = try cached_anchors path with _ -> [] in
            if not (List.mem fragment anchors) then
              errors := (Printf.sprintf "%s: missing anchor #%s in %s" page fragment path) :: !errors
        | Some _ -> ()

let js_row_count content =
  String.split_on_char '\n' content
  |> List.fold_left (fun total line ->
      if String.starts_with ~prefix:"[" line then total + 1 else total) 0

let index_value_rows path =
  if not (Sys.file_exists path) then None
  else
    let soup = Soup.parse (Fs.read_file path) in
    Some (soup $$ "table tr" |> to_list
      |> List.filter (fun row ->
          match row $$ "td" |> to_list with
          | [_; _] -> List.length (row $$ "td a[href]" |> to_list) >= 2
          | _ -> false)
      |> List.length)

let node_missing = "node not found in PATH; cannot check JavaScript syntax"

(* Syntax-check a JavaScript file with [node --check]. A missing [node] is an
   error: the check must not pass without having run. *)
let node_check path =
  match Unix.create_process "node" [|"node"; "--check"; path|] Unix.stdin Unix.stdout Unix.stderr with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> Error node_missing
  | pid ->
      match snd (Unix.waitpid [] pid) with
      | Unix.WEXITED 0 -> Ok ()
      | Unix.WEXITED 127 -> Error node_missing
      | _ -> Error "node --check failed"

(* "4.11/" and "4.11" must name the same root: pages directly under it are
   recognized by comparing their directory with it. *)
let rec strip_trailing_slashes path =
  let length = String.length path in
  if length > 1 && path.[length - 1] = '/' then strip_trailing_slashes (String.sub path 0 (length - 1))
  else path

(* The windows-1252 byte that decodes to [u], if any; Latin-1 for the rest
   of U+0000..U+00FF. *)
let cp1252_byte u =
  match Uchar.to_int u with
  | c when c <= 0xFF -> Some c
  | 0x20AC -> Some 0x80 | 0x201A -> Some 0x82 | 0x0192 -> Some 0x83
  | 0x201E -> Some 0x84 | 0x2026 -> Some 0x85 | 0x2020 -> Some 0x86
  | 0x2021 -> Some 0x87 | 0x02C6 -> Some 0x88 | 0x2030 -> Some 0x89
  | 0x0160 -> Some 0x8A | 0x2039 -> Some 0x8B | 0x0152 -> Some 0x8C
  | 0x017D -> Some 0x8E | 0x2018 -> Some 0x91 | 0x2019 -> Some 0x92
  | 0x201C -> Some 0x93 | 0x201D -> Some 0x94 | 0x2022 -> Some 0x95
  | 0x2013 -> Some 0x96 | 0x2014 -> Some 0x97 | 0x02DC -> Some 0x98
  | 0x2122 -> Some 0x99 | 0x0161 -> Some 0x9A | 0x203A -> Some 0x9B
  | 0x0153 -> Some 0x9C | 0x017E -> Some 0x9E | 0x0178 -> Some 0x9F
  | _ -> None

(* [mojibake content] is the first run of characters in the UTF-8 string
   [content] whose windows-1252 bytes form a multi-byte UTF-8 sequence, such
   as "âˆ£" for "∣": the trace of UTF-8 decoded a second time. *)
let mojibake content =
  let uchars =
    let rec decode index acc =
      if index >= String.length content then Array.of_list (List.rev acc)
      else
        let d = String.get_utf_8_uchar content index in
        decode (index + Uchar.utf_decode_length d) (Uchar.utf_decode_uchar d :: acc) in
    decode 0 [] in
  let continuation i =
    i < Array.length uchars &&
    match cp1252_byte uchars.(i) with Some b -> b land 0xC0 = 0x80 | None -> false in
  let rec scan i =
    if i >= Array.length uchars then None
    else
      let length = match cp1252_byte uchars.(i) with
        | Some b when b >= 0xC2 && b <= 0xDF -> 2
        | Some b when b >= 0xE0 && b <= 0xEF -> 3
        | Some b when b >= 0xF0 && b <= 0xF4 -> 4
        | _ -> 0 in
      if length > 0 && List.for_all continuation (List.init (length - 1) (fun k -> i + 1 + k)) then begin
        let buffer = Buffer.create 16 in
        Array.iter (Buffer.add_utf_8_uchar buffer) (Array.sub uchars i length);
        Some (Buffer.contents buffer)
      end else scan (i + 1) in
  scan 0

let verify root =
  let root = strip_trailing_slashes root in
  Hashtbl.clear anchor_cache;
  let errors = ref [] in
  let files = Fs.html_files root in
  List.iter (fun file ->
      let content = Fs.read_file file in
      if not (String.is_valid_utf_8 content) then errors := (file ^ ": invalid UTF-8") :: !errors
      else Option.iter (fun run -> errors := (file ^ ": double-decoded UTF-8 " ^ run) :: !errors)
          (mojibake content);
      let soup = Soup.parse content in
      if not (Html.exists soup "header#sidebar") then errors := (file ^ ": missing #sidebar header") :: !errors;
      if not (Html.exists soup "#sidebar-button") then errors := (file ^ ": missing #sidebar-button") :: !errors;
      if not (Html.exists soup "script[src='navigation.js']") then errors := (file ^ ": missing navigation.js") :: !errors;
      soup $$ "a[href]" |> to_list |> List.iter (fun anchor ->
          let value = Soup.attribute "href" anchor |> Option.value ~default:"" in
          check_reference errors file "href" value);
      ((soup $$ "img[src]" |> to_list) @ (soup $$ "script[src]" |> to_list) @
       (soup $$ "link[href]" |> to_list)) |> List.iter (fun node ->
          let key = if Soup.attribute "src" node <> None then "src" else "href" in
          Option.iter (check_reference errors file key) (Soup.attribute key node));
      if Filename.dirname file = root then begin
        soup $$ "a[href]" |> to_list |> List.iter (fun anchor ->
            let target = Soup.attribute "href" anchor |> Option.value ~default:"" in
            if String.starts_with ~prefix:"libref/" target ||
               String.starts_with ~prefix:"compilerlibref/" target then
              errors := (file ^ ": stale API link " ^ target) :: !errors)
      end) files;
  List.iter (fun api_dir ->
      let index_js = api_dir // "index.js" in
      let values = api_dir // "index_values.html" in
      if Sys.file_exists values && Sys.file_exists index_js then begin
        let actual = js_row_count (Fs.read_file index_js) in
        (match index_value_rows values with
         | Some expected when expected <> actual ->
             errors := (Printf.sprintf "%s: index.js has %d rows; expected %d" index_js actual expected) :: !errors
         | _ -> ());
        match node_check index_js with
        | Ok () -> ()
        | Error message -> errors := (index_js ^ ": " ^ message) :: !errors
      end else if Sys.file_exists values then errors := (index_js ^ ": index.js missing") :: !errors)
    ([root // "api"; root // "api" // "compilerlibref"]);
  let config =
    try
      let version = Filename.basename root in
      Some (Version_config.for_version version)
    with Invalid_argument _ -> None in
  (match config with
   | None -> ()
   | Some cfg ->
       let has_prefix prefix =
         Sys.readdir root |> Array.to_list |> List.exists (fun file -> String.starts_with ~prefix file) in
       if not (Sys.file_exists (root // "notes")) then errors := (root ^ ": notes/ missing") :: !errors;
       if not (has_prefix ("ocaml-" ^ cfg.version ^ "-refman")) then
         errors := (root ^ ": ocaml-" ^ cfg.version ^ "-refman* missing") :: !errors);
  List.rev !errors

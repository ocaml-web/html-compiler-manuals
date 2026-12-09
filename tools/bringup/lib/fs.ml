let ( // ) = Filename.concat

let rec mkdir_p path =
  if path <> "" && path <> Filename.dirname path && not (Sys.file_exists path) then begin
    mkdir_p (Filename.dirname path);
    Unix.mkdir path 0o755
  end

let ensure_parent path = mkdir_p (Filename.dirname path)

let rec remove_tree path =
  if Sys.file_exists path then
    match (Unix.lstat path).Unix.st_kind with
    | Unix.S_DIR ->
        Sys.readdir path |> Array.iter (fun entry -> remove_tree (path // entry));
        Unix.rmdir path
    | _ -> Unix.unlink path

let copy_channel ic oc =
  let buffer = Bytes.create 65536 in
  let rec loop () =
    match input ic buffer 0 (Bytes.length buffer) with
    | 0 -> ()
    | n -> output oc buffer 0 n; loop ()
  in
  loop ()

let copy_file src dst =
  ensure_parent dst;
  let ic = open_in_bin src in
  let oc = open_out_bin dst in
  Fun.protect
    ~finally:(fun () -> close_in_noerr ic; close_out_noerr oc)
    (fun () -> copy_channel ic oc)

let read_file path =
  let ic = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr ic)
    (fun () -> really_input_string ic (in_channel_length ic))

let write_file path contents =
  ensure_parent path;
  let oc = open_out_bin path in
  Fun.protect ~finally:(fun () -> close_out_noerr oc)
    (fun () -> output_string oc contents)

(* Regular .html files below [root], without following symbolic links. *)
let rec html_files root =
  if not (Sys.file_exists root) then []
  else
    Sys.readdir root |> Array.to_list
    |> List.concat_map (fun name ->
        let path = root // name in
        match (Unix.lstat path).Unix.st_kind with
        | Unix.S_DIR -> html_files path
        | Unix.S_REG when Filename.check_suffix name ".html" -> [path]
        | _ -> [])

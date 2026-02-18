let s:mkdp_root_dir = expand('<sfile>:h:h:h')
let s:mkdp_opts = {}
let s:is_vim = !has('nvim')
let s:mkdp_channel_id = s:is_vim ? v:null : -1
let s:mkdp_last_cmd = []
let s:mkdp_stdout = []
let s:mkdp_stderr = []

function! s:to_lines(msgs) abort
  if type(a:msgs) == type([])
    let l:lines = copy(a:msgs)
  elseif type(a:msgs) == type('')
    let l:lines = split(a:msgs, '\n')
  else
    let l:lines = [string(a:msgs)]
  endif
  return filter(l:lines, { _, v -> type(v) == type('') && v !=# '' })
endfunction

function! s:append_output(stream, msgs) abort
  let l:lines = s:to_lines(a:msgs)
  if empty(l:lines) | return [] | endif
  if a:stream ==# 'stderr'
    call extend(s:mkdp_stderr, l:lines)
  else
    call extend(s:mkdp_stdout, l:lines)
  endif
  return l:lines
endfunction

function! s:cmd_to_string(cmd) abort
  if type(a:cmd) == type([])
    return join(map(copy(a:cmd), 'string(v:val)'), ' ')
  endif
  return string(a:cmd)
endfunction

function! s:on_stdout(chan_id, msgs, ...) abort
  " stdout is captured and shown in full only when startup fails.
  call s:append_output('stdout', a:msgs)
endfunction
function! s:on_stderr(chan_id, msgs, ...) abort
  let l:lines = s:append_output('stderr', a:msgs)
  if !empty(l:lines)
    call mkdp#util#echo_messages('Error', map(l:lines, { _, v -> '[markdown-preview.nvim][stderr] ' . v }))
  endif
endfunction
function! s:on_exit(chan_id, code, ...) abort
  if a:code !=# 0
    let l:cmd = empty(s:mkdp_last_cmd) ? '<unknown>' : s:cmd_to_string(s:mkdp_last_cmd)
    let l:msgs = [
          \ '[markdown-preview.nvim] Markdown preview server exited unexpectedly.',
          \ 'Exit code: ' . a:code,
          \ 'Command: ' . l:cmd,
          \ ]
    if !empty(s:mkdp_stderr)
      call add(l:msgs, '--- stderr ---')
      call extend(l:msgs, s:mkdp_stderr)
    endif
    if !empty(s:mkdp_stdout)
      call add(l:msgs, '--- stdout ---')
      call extend(l:msgs, s:mkdp_stdout)
    endif
    if empty(s:mkdp_stderr) && empty(s:mkdp_stdout)
      call add(l:msgs, '(No stdout/stderr output captured)')
    endif
    call mkdp#util#echo_messages('Error', l:msgs)
  endif
  let s:mkdp_stdout = []
  let s:mkdp_stderr = []
  let s:mkdp_channel_id = s:is_vim ? v:null : -1
endfunction

function! s:start_vim_server(cmd) abort
  let options = {
        \ 'in_mode': 'json',
        \ 'out_mode': 'json',
        \ 'err_mode': 'nl',
        \ 'out_cb': function('s:on_stdout'),
        \ 'err_cb': function('s:on_stderr'),
        \ 'exit_cb': function('s:on_exit'),
        \ 'env': {
        \   'VIM_NODE_RPC': 1,
        \ }
        \}
  if has("patch-8.1.350")
    let options['noblock'] = 1
  endif
  let l:job = job_start(a:cmd, options)
  let l:status = job_status(l:job)
  if l:status !=# 'run'
    echohl Error | echon 'Failed to start vim-node-rpc service' | echohl None
    return
  endif
  let s:mkdp_channel_id = l:job
endfunction

function! mkdp#rpc#start_server() abort
  let s:mkdp_stdout = []
  let s:mkdp_stderr = []
  let s:mkdp_last_cmd = []
  let l:mkdp_server_script = s:mkdp_root_dir . '/app/bin/markdown-preview-' . mkdp#util#get_platform()
  if executable(l:mkdp_server_script)
    let l:cmd = [l:mkdp_server_script, '--path', s:mkdp_root_dir . '/app/server.js']
  elseif executable('node')
    let l:mkdp_server_script = s:mkdp_root_dir . '/app/index.js'
    let l:cmd = ['node', l:mkdp_server_script, '--path', s:mkdp_root_dir . '/app/server.js']
  endif
  if exists('l:cmd')
    let s:mkdp_last_cmd = copy(l:cmd)
    if s:is_vim
      call s:start_vim_server(l:cmd)
    else
      let l:nvim_optons = {
            \ 'rpc': 1,
            \ 'on_stdout': function('s:on_stdout'),
            \ 'on_stderr': function('s:on_stderr'),
            \ 'on_exit': function('s:on_exit')
            \ }
      let s:mkdp_channel_id = jobstart(l:cmd, l:nvim_optons)
    endif
  else
    call mkdp#util#echo_messages('Error', 'Pre build and node is not found')
  endif
endfunction

function! mkdp#rpc#stop_server() abort
  if s:is_vim
    if s:mkdp_channel_id !=# v:null
      let l:status = job_status(s:mkdp_channel_id)
      if l:status ==# 'run'
        call mkdp#rpc#request(s:mkdp_channel_id, 'close_all_pages')
        try
          call job_stop(s:mkdp_channel_id)
        catch /.*/
        endtry
      endif
    endif
    let s:mkdp_channel_id = v:null
  else
    if s:mkdp_channel_id !=# -1
      call rpcrequest(s:mkdp_channel_id, 'close_all_pages')
      try
        call jobstop(s:mkdp_channel_id)
      catch /.*/
      endtry
    endif
    let s:mkdp_channel_id = -1
  endif
  let b:MarkdownPreviewToggleBool = 0
endfunction

function! mkdp#rpc#get_server_status() abort
  if s:is_vim && s:mkdp_channel_id ==# v:null
    return -1
  elseif !s:is_vim && s:mkdp_channel_id ==# -1
    return -1
  endif
  return 1
endfunction

function! mkdp#rpc#preview_refresh() abort
  if s:is_vim
    if s:mkdp_channel_id !=# v:null
      call mkdp#rpc#notify(s:mkdp_channel_id, 'refresh_content', { 'bufnr': bufnr('%') })
    endif
  else
    if s:mkdp_channel_id !=# -1
      call rpcnotify(s:mkdp_channel_id, 'refresh_content', { 'bufnr': bufnr('%') })
    endif
  endif
endfunction

function! mkdp#rpc#preview_close() abort
  if s:is_vim
    if s:mkdp_channel_id !=# v:null
      call mkdp#rpc#notify(s:mkdp_channel_id, 'close_page', { 'bufnr': bufnr('%') })
    endif
  else
    if s:mkdp_channel_id !=# -1
      call rpcnotify(s:mkdp_channel_id, 'close_page', { 'bufnr': bufnr('%') })
    endif
  endif
  let b:MarkdownPreviewToggleBool = 0
  call mkdp#autocmd#clear_buf()
endfunction

function! mkdp#rpc#open_browser() abort
  if s:is_vim
    if s:mkdp_channel_id !=# v:null
      call mkdp#rpc#notify(s:mkdp_channel_id, 'open_browser', { 'bufnr': bufnr('%') })
    endif
  else
    if s:mkdp_channel_id !=# -1
      call rpcnotify(s:mkdp_channel_id, 'open_browser', { 'bufnr': bufnr('%') })
    endif
  endif
endfunction

function! mkdp#rpc#request(clientId, method, ...) abort
  let args = get(a:, 1, [])
  let res = ch_evalexpr(a:clientId, [a:method, args], {'timeout': 5000})
  if type(res) == 1 && res ==# '' | return '' | endif
  let [l:errmsg, res] =  res
  if l:errmsg
    echohl Error | echon '[rpc.vim] client error: '.l:errmsg | echohl None
  else
    return res
  endif
endfunction

function! mkdp#rpc#notify(clientId, method, ...) abort
  let args = get(a:000, 0, [])
  " use 0 as vim request id
  let data = json_encode([0, [a:method, args]])
  call ch_sendraw(s:mkdp_channel_id, data."\n")
endfunction

import os
import os.cmdline
import time

fn build(entrypoint string) string {
	name := os.file_name(entrypoint).all_before_last('.')
	ext := $if windows { '.exe' } $else { '' }
	out_path := os.join_path(os.temp_dir(), 'netio_example_${name}_${os.getpid()}${ext}')
	mut cmd := [
		'v',
		'-Wfatal-errors',
		'-d',
		'netio_test',
		'-n',
		'-path',
		'${@VMODROOT}/../|@vlib',
	]
	ci_vflags := cmdline.split(os.getenv('CI_RUN_VFLAGS')) or { [] }
	cmd << ci_vflags
	if '-cc' !in ci_vflags {
		$if gcc {
			cmd << ['-cc', 'gcc']
		} $else $if clang {
			cmd << ['-cc', 'clang']
		} $else $if msvc {
			cmd << ['-cc', 'msvc']
		} $else $if windows {
			cmd << ['-cc', 'gcc']
		}
	}
	cmd << [
		'-o',
		out_path,
		entrypoint,
	]
	dump(cmd)
	res := os.exec(cmd)
	if res.exit_code != 0 {
		dump(res)
	}
	assert res.exit_code == 0
	return out_path
}

fn run(entrypoint string) os.Result {
	bin := build(entrypoint)
	defer {
		os.rm(bin) or {}
	}
	return os.exec([bin])
}

fn run_pair(server_entrypoint string, client_entrypoint string) []os.Result {
	server_bin := build(server_entrypoint)
	defer {
		os.rm(server_bin) or {}
	}
	client_bin := build(client_entrypoint)
	defer {
		os.rm(client_bin) or {}
	}

	mut threads := []thread os.Result{}
	threads << spawn os.exec([server_bin])
	time.sleep(time.millisecond * 500)
	threads << spawn os.exec([client_bin])
	return threads.wait()
}

fn test_example_host_fqdn() {
	r := run('examples/host_fqdn.v')
	dump(r.output)
	// host_fqdn may return empty string and this is also fine. So check exit_code only.
	assert r.exit_code == 0
}

fn test_example_tcp_echo_server() {
	expect_server := 'Listening on 127.0.0.1:1088...
	|Accpeted connection. Remote address: 127.0.0.1, remote port: 1234
	|Received from client: 18 bytes, data: Hello from client!
	|Sent to the client: 18 bytes, data: Hello from client!'.strip_margin()

	expect_client := 'Connected to server 127.0.0.1:1088...
	|Sent to the server: 18 bytes, data: Hello from client!
	|Received from server: 18 bytes, data: Hello from client!'.strip_margin()

	results := run_pair('examples/tcp_echo_server.v', 'examples/tcp_echo_client.v')

	// result.output contains the string with lots of trailing zeros, so we
	// use limit() to shrink the output string to the expected length.
	for result in results {
		dump(result)
		assert result.exit_code == 0
		if result.output.contains('Listening') {
			assert result.output.limit(expect_server.len) == expect_server
		} else {
			assert result.output.limit(expect_client.len) == expect_client
		}
	}
}

fn test_example_listen_on_anyaddr() {
	expect_server := 'Received from client: 18 bytes, data: Hello from client!'.strip_margin()
	expect_client := 'Connected to server 127.0.0.1:1088...
	|Sent to the server: 18 bytes, data: Hello from client!
	|Received from server: 18 bytes, data: Hello from client!'.strip_margin()

	results := run_pair('examples/listen_on_anyaddr.v', 'examples/tcp_echo_client.v')

	for result in results {
		dump(result)
		assert result.exit_code == 0
		if result.output.contains('Listening') {
			assert result.output.contains(expect_server)
		} else {
			assert result.output.limit(expect_client.len) == expect_client
		}
	}
}

// test_example_simple_chat is temporary disabled due memory leak, probably V bug
/*
fn test_example_simple_chat() {
	expect_client := "Connected to server 127.0.0.1:1088
	|Type 'quit' or 'exit' to end the chat.
	|Server: pong
	|Client requested to end chat. Closing connection.
	|Client socket closed.".strip_margin()

	mut threads := []thread os.Result{}
	threads << spawn run('examples/simple_chat_server.v')
	time.sleep(time.second * 1)
	threads << spawn run('examples/simple_chat_client.v')
	results := threads.wait()

	for result in results {
		dump(result)
		assert result.exit_code == 0
		if result.output.contains('Server listening') {
			// Remote port in "Connection accepted from" varies by platform.
			assert result.output.contains('Server listening on 0.0.0.0:1088')
			assert result.output.contains('Client: ping')
			assert result.output.contains('Client: quit')
		} else {
			assert result.output.limit(expect_client.len) == expect_client
		}
	}
}
*/

$if !windows {
	fn test_example_dgram_socket_server() {
		path := $if windows {
			r'C:\\Temp\dgram_socket_server.sock'
		} $else {
			'/tmp/dgram_socket_server.sock'
		}
		expect_server := 'Listening on ${path}...
	|Data received (5 bytes): hello
	|Data received (5 bytes): world
	|Data received (4 bytes): over
	|Data received (5 bytes): dgram
	|Data received (4 bytes): unix
	|Data received (6 bytes): socket'.strip_margin()
		expect_client := 'Sending data to ${path}...
	|Sent 5 bytes
	|Sent 5 bytes
	|Sent 4 bytes
	|Sent 5 bytes
	|Sent 4 bytes
	|Sent 6 bytes
	|Sent 4 bytes'.strip_margin()

		results := run_pair('examples/dgram_socket_server.v', 'examples/dgram_socket_client.v')

		for result in results {
			dump(result)
			assert result.exit_code == 0
			if result.output.contains('Listening') {
				assert result.output.limit(expect_server.len) == expect_server
			} else {
				assert result.output.limit(expect_client.len) == expect_client
			}
		}
	}
}

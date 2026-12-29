import os
import os.cmdline
import time

fn run(entrypoint string) os.Result {
	mut cmd := [
		'v',
		'-Wfatal-errors',
		'-d',
		'netio_test',
		'-n',
		'-path',
		'${@VMODROOT}/../|@vlib',
	]
	cmd << cmdline.split(os.getenv('CI_RUN_VFLAGS')) or { [] }
	$if gcc {
		cmd << ['-cc', 'gcc']
	} $else $if clang {
		cmd << ['-cc', 'clang']
	} $else $if msvc {
		cmd << ['-cc', 'msvc']
	} $else $if windows {
		cmd << ['-cc', 'gcc']
	}
	cmd << [
		'run',
		'${entrypoint}',
	]
	dump(cmd)
	return os.exec(cmd)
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

	mut threads := []thread os.Result{}
	threads << spawn run('examples/tcp_echo_server.v')
	time.sleep(time.second * 1)
	threads << spawn run('examples/tcp_echo_client.v')
	results := threads.wait()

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

	mut threads := []thread os.Result{}
	threads << spawn run('examples/listen_on_anyaddr.v')
	time.sleep(time.second * 1)
	threads << spawn run('examples/tcp_echo_client.v')
	results := threads.wait()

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

		mut threads := []thread os.Result{}
		threads << spawn run('examples/dgram_socket_server.v')
		time.sleep(time.second * 1)
		threads << spawn run('examples/dgram_socket_client.v')
		results := threads.wait()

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

import netio
import encoding.binary

fn test_socket_addr_new_ipv4() {
	addr := netio.SocketAddr.new_ipv4([u8(127), 0, 0, 1]!, 1080)
	assert addr.str() == '127.0.0.1:1080'
}

fn test_socket_addr_new_ipv6() {
	addr := netio.SocketAddr.new_ipv6([u8(0xfd), 0xf1, 0x72, 0xd1, 0x00, 0x33, 0x00, 0x00, 0x00,
		0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x47]!, 25535)
	assert addr.str() == '[fdf1:72d1:0033:0000:0000:0000:0000:0247]:25535'
}

fn test_socket_addr_new_unix() {
	path := $if windows { r'\\.\pipe\app.sock' } $else { '/run/app.sock' }
	addr := netio.SocketAddr.new_unix(path)!
	assert addr.str() == path
}

fn test_socket_addr_is_empty() {
	assert unsafe { netio.SocketAddr.new(netio.af_unspec, 16).is_empty() }
	assert netio.SocketAddr{}.is_empty()
	assert !netio.SocketAddr.new_ipv4([u8(127), 0, 0, 1]!, 16).is_empty()
}

fn test_socket_addr_family_ptr_size() {
	addr := netio.SocketAddr.new_ipv4([u8(127), 0, 0, 1]!, 1080)
	assert addr.family() == netio.af_inet
	assert !isnil(addr.ptr())
	assert addr.size() == 16
}

fn test_socket_addr_from_ptr() {
	orig := netio.SocketAddr.new_ipv4([u8(127), 0, 0, 1]!, 8080)
	cpy := unsafe { netio.SocketAddr.from_ptr_copy(orig.ptr(), int(orig.size()))! }
	assert cpy.str() == orig.str()

	borrowed := unsafe { netio.SocketAddr.from_ptr(orig.ptr(), int(orig.size()))! }
	assert borrowed.str() == orig.str()
}

fn test_socket_addr_write() {
	mut addr := unsafe { netio.SocketAddr.new(netio.af_inet, 16) }
	unsafe {
		addr.write(binary.big_endian_get_u16(u16(1080)))!
		addr.write([u8(127), 0, 0, 1])!
	}
	assert addr.str() == '127.0.0.1:1080'
}

fn test_socket_addr_new_unix_too_long() {
	long_path := '/tmp/' + 'x'.repeat(netio.max_unix_path_len + 1)
	netio.SocketAddr.new_unix(long_path) or {
		assert err.msg().contains('too long unix socket path')
		return
	}
	assert false, 'expected error for too long unix socket path'
}

fn test_socket_addr_getters_ipv4() {
	addr := netio.SocketAddr.new_ipv4([u8(192), 168, 1, 7]!, 8080)
	assert addr.port() == 8080
	assert addr.ipv4()? == [u8(192), 168, 1, 7]!
	assert addr.ipv6() == none
	assert addr.unix_path() == none
	assert addr.flow_info() == 0
	assert addr.scope_id() == 0
}

fn test_socket_addr_getters_ipv6() {
	ip := [u8(0xfd), 0xf1, 0x72, 0xd1, 0x00, 0x33, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
		0x02, 0x47]!
	addr := netio.SocketAddr.new_ipv6(ip, 25535, flow_info: 0x12345, scope_id: 3)
	assert addr.port() == 25535
	assert addr.ipv6()? == ip
	assert addr.ipv4() == none
	assert addr.flow_info() == 0x12345
	assert addr.scope_id() == 3
}

fn test_socket_addr_getters_unix() {
	path := $if windows { r'\\.\pipe\app.sock' } $else { '/run/app.sock' }
	addr := netio.SocketAddr.new_unix(path)!
	assert addr.unix_path()? == path
	assert addr.port() == 0
	assert addr.ipv4() == none
	assert addr.ipv6() == none
}

fn test_socket_addr_getters_other_family() {
	addr := unsafe { netio.SocketAddr.new(netio.af_unspec, 16) }
	assert addr.port() == 0
	assert addr.ipv4() == none
	assert addr.ipv6() == none
	assert addr.unix_path() == none
	empty := netio.SocketAddr{}
	assert empty.port() == 0
	assert empty.ipv4() == none
}

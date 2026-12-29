module netio

import time

$if windows {
	#flag -lws2_32
	#include <winsock2.h>

	struct C.WSAData {}

	fn C.WSAStartup(u16, &C.WSAData) i32
	fn C.WSACleanup() i32

	const wsa_version = u32(0x0202)

	fn init() {
		mut wsadata := C.WSAData{}
		if C.WSAStartup(wsa_version, &wsadata) != 0 {
			panic('netio: WSAStartup failed')
		}
	}

	fn cleanup() {
		_ := C.WSACleanup()
	}
} $else {
	#include <sys/socket.h>
	#include <sys/time.h>
	#include <netinet/in.h>
}

fn C.socket(i32, i32, i32) i32
fn C.bind(i32, voidptr, u32) i32
fn C.connect(i32, voidptr, u32) i32
fn C.listen(i32, i32) i32
fn C.accept(i32, voidptr, voidptr) i32
fn C.shutdown(i32, i32) i32
fn C.setsockopt(i32, i32, i32, voidptr, u32) i32
fn C.getsockopt(i32, i32, i32, voidptr, &u32) i32
fn C.getsockname(i32, voidptr, &u32) i32
fn C.getpeername(i32, voidptr, &u32) i32
fn C.recv(i32, voidptr, uint, i32) i32
fn C.recvfrom(i32, voidptr, uint, i32, voidptr, &u32) i32
fn C.send(i32, voidptr, uint, i32) i32
fn C.sendto(i32, voidptr, uint, i32, voidptr, u32) i32

$if windows {
	fn C.closesocket(i32) i32
} $else {
	fn C.close(i32) i32
}

pub struct Socket {
pub:
	fd int = -1
}

// Socket.new creates the new socket.
// See [socket(7)](https://man7.org/linux/man-pages/man7/socket.7.html) and
// [socket(3)](https://man7.org/linux/man-pages/man3/socket.3p.html) for details.
pub fn Socket.new(domain AddrFamily, st SocketType, proto Protocol) !Socket {
	fd := C.socket(i32(domain), i32(st), i32(proto))
	$if windows {
		if fd == C.INVALID_SOCKET {
			return last_error()
		}
	} $else {
		if fd == -1 {
			return last_error()
		}
	}
	return Socket{
		fd: fd
	}
}

// type reports the actual socket type. Look for `sock_*` constants.
pub fn (s Socket) type() !SocketType {
	return s.get_option[SocketType](sol_socket, so_type)!
}

// Socket shutdown modes. See [shutdown(3p)](https://man7.org/linux/man-pages/man3/shutdown.3p.html) for details.
pub enum Shutdown {
	read
	write
	read_and_write
}

// connect connects a socket. See [connect(3p)](https://man7.org/linux/man-pages/man3/connect.3p.html) for details.
pub fn (s Socket) connect(addr SocketAddr) ! {
	if C.connect(s.fd, addr.ptr(), addr.size()) == -1 {
		return last_error()
	}
}

// bind binds a name to a socket. See [bind(3p)](https://man7.org/linux/man-pages/man3/bind.3p.html) for details.
pub fn (s Socket) bind(addr SocketAddr) ! {
	if C.bind(s.fd, addr.ptr(), addr.size()) == -1 {
		return last_error()
	}
}

// listen starts listening for socket connections and limit the queue of incoming connections.
// See [listen(3p)](https://man7.org/linux/man-pages/man3/listen.3p.html) for details.
pub fn (s Socket) listen(backlog int) ! {
	if C.listen(s.fd, backlog) == -1 {
		return last_error()
	}
}

// accept accepts a new connection on a socket.
// The return values are the new socket connected to remote and the remote socket address.
// See [accept(3p)](https://man7.org/linux/man-pages/man3/accept.3p.html) for details.
pub fn (s Socket) accept() !(Socket, SocketAddr) {
	mut sock_addr_storage := voidptr(&SocketAddrStorage{})
	mut sock_addr_len := sizeof(SocketAddrStorage)
	fd := C.accept(s.fd, sock_addr_storage, &sock_addr_len)
	if fd == -1 {
		return last_error()
	}
	sock := Socket{
		fd: fd
	}
	sock_addr := unsafe {
		SocketAddr.from_ptr(sock_addr_storage, int(sock_addr_len))!
	}
	return sock, sock_addr
}

// accept_addr accepts a new connection on a socket.
// This function does exactly the same as `accept`, but allows you to specify your
// own sockaddr instance instead of creating a new one on each call.
//
// Example:
// ```v
// import netio
//
// addr := netio.SocketAddr.new_ipv6([16]u8{}, 9999) // [::]:9999
// mut socket := netio.Socket.new(netio.af_inet6, netio.sock_stream, 0)!
//
// socket.set_option(netio.sol_socket, netio.so_reuseaddr, 1)!
// socket.set_option(netio.ipproto_ipv6, netio.ipv6_v6only, 0)!
// socket.bind(addr)!
// socket.listen(10)!
//
// println('Listening on tcp://${addr}, try connect to it via telnet...')
// mut peer_addr := unsafe { netio.SocketAddr.new(netio.af_unspec, sizeof(netio.SocketAddrStorage)) }
// new_socket := socket.accept_addr(mut peer_addr)!
//
// dump(peer_addr)
// dump(peer_addr.family()) // 10 (AF_INET6)
// dump(peer_addr.size())   // 28
//
// new_socket.close()!
// socket.close()!
// ```
pub fn (s Socket) accept_addr(mut addr SocketAddr) !Socket {
	mut sa := addr.ptr()
	mut len := addr.size()
	fd := C.accept(s.fd, sa, &len)
	if fd == -1 {
		return last_error()
	}
	addr.len = int(len)
	return Socket{fd}
}

// accept_no_addr accepts a new connection on a socket.
// Unlike accept and accept_addr this function does not provide peer address.
pub fn (s Socket) accept_no_addr() !Socket {
	fd := C.accept(s.fd, unsafe { nil }, unsafe { nil })
	if fd == -1 {
		return last_error()
	}
	return Socket{fd}
}

fn (s Socket) set_option_raw(level SocketLevel, option SocketOption, value voidptr, size u32) ! {
	if C.setsockopt(s.fd, i32(level), i32(option), value, size) == -1 {
		return last_error()
	}
}

// set_option sets the socket option. The value is passed to setsockopt(3p) with the
// size of its type `T`. Boolean values are passed as 32-bit `int` (1 or 0), as required by
// the socket API.
//
// Use `Timeval` or `time.Duration` for `so_rcvtimeo` and `so_sndtimeo`, and `Linger`
// for `so_linger`. `time.Duration` is converted to `Timeval` (or to a 32-bit integer
// with the timeout in milliseconds on Windows, as the platform expects). The duration
// must not be negative. A zero duration disables the timeout.
//
// See [socket(7)](https://man7.org/linux/man-pages/man7/socket.7.html)
// and [setsockopt(3p)](https://man7.org/linux/man-pages/man3/setsockopt.3p.html) for details.
//
// Example:
// ```v
// import netio
// import time
// mut socket := netio.Socket.new(netio.af_inet, netio.sock_stream, 0)!
// socket.set_option(netio.sol_socket, netio.so_rcvtimeo, 5 * time.second)!
// ```
// Note: Be careful with types, wrong one can crash your program.
pub fn (s Socket) set_option[T](level SocketLevel, option SocketOption, value T) ! {
	$if T is time.Duration {
		if value < 0 {
			return error('${@METHOD}: negative duration')
		}
		$if windows {
			mut ms := i64(value / time.millisecond)
			if ms == 0 && value > 0 {
				ms = 1 // do not turn a short non-zero timeout into "no timeout"
			}
			if ms > max_i32 {
				return error('${@METHOD}: duration is too long')
			}
			v := i32(ms)
			s.set_option_raw(level, option, &v, u32(sizeof(i32)))!
		} $else {
			tv := Timeval{
				tv_sec:  i64(value / time.second)
				tv_usec: i64((value % time.second) / time.microsecond)
			}
			s.set_option_raw(level, option, &tv, u32(sizeof(Timeval)))!
		}
	} $else $if T is bool {
		v := i32(value)
		s.set_option_raw(level, option, &v, u32(sizeof(i32)))!
	} $else {
		s.set_option_raw(level, option, &value, u32(sizeof(T)))!
	}
}

fn (s Socket) get_option_raw(level SocketLevel, option SocketOption, value voidptr, size &u32) ! {
	if C.getsockopt(s.fd, i32(level), i32(option), value, size) == -1 {
		return last_error()
	}
}

// get_option gets the socket option. The buffer of `sizeof(T)` bytes is passed to
// getsockopt(3p). Boolean options are read as 32-bit `int` and converted to `bool`.
// Use `time.Duration` as `T` to read `so_rcvtimeo` and `so_sndtimeo` as a duration
// (the `Timeval`, or milliseconds on Windows, is converted automatically).
// See [socket(7)](https://man7.org/linux/man-pages/man7/socket.7.html)
// and [getsockopt(3p)](https://man7.org/linux/man-pages/man3/getsockopt.3p.html) for details.
// Example:
// ```v
// import netio
// mut socket := netio.Socket.new(netio.af_inet, netio.sock_stream, 0)!
// socket.set_option(netio.sol_socket, netio.so_reuseaddr, 1)!
// assert socket.get_option[int](netio.sol_socket, netio.so_reuseaddr)! == 1
// ```
// Note: Be careful with types, wrong one can crash your program.
pub fn (s Socket) get_option[T](level SocketLevel, option SocketOption) !T {
	$if T is time.Duration {
		$if windows {
			mut v := i32(0)
			mut size := u32(sizeof(i32))
			s.get_option_raw(level, option, &v, &size)!
			return time.Duration(i64(v) * time.millisecond)
		} $else {
			mut tv := Timeval{}
			mut size := u32(sizeof(Timeval))
			s.get_option_raw(level, option, &tv, &size)!
			return time.Duration(tv.tv_sec * time.second + tv.tv_usec * time.microsecond)
		}
	} $else $if T is bool {
		mut v := i32(0)
		mut size := u32(sizeof(i32))
		s.get_option_raw(level, option, &v, &size)!
		return v != 0
	} $else {
		mut result := T{}
		mut size := u32(sizeof(T))
		s.get_option_raw(level, option, &result, &size)!
		return result
	}
}

// local_addr returns the local address the socket is bound to.
// See [getsockname(3p)](https://man7.org/linux/man-pages/man3/getsockname.3p.html) for details.
pub fn (s Socket) local_addr() !SocketAddr {
	mut storage := voidptr(&SocketAddrStorage{})
	mut len := u32(sizeof(SocketAddrStorage))
	if C.getsockname(s.fd, storage, &len) == -1 {
		return last_error()
	}
	return unsafe { SocketAddr.from_ptr(storage, int(len))! }
}

// peer_addr returns the address of the peer connected to the socket.
// It returns an error if the socket is not connected.
// See [getpeername(3p)](https://man7.org/linux/man-pages/man3/getpeername.3p.html) for details.
pub fn (s Socket) peer_addr() !SocketAddr {
	mut storage := voidptr(&SocketAddrStorage{})
	mut len := u32(sizeof(SocketAddrStorage))
	if C.getpeername(s.fd, storage, &len) == -1 {
		return last_error()
	}
	return unsafe { SocketAddr.from_ptr(storage, int(len))! }
}

// recv receives a message from a connected socket.
// See [recv(3p)](https://man7.org/linux/man-pages/man3/recv.3p.html) for details.
pub fn (s Socket) recv(mut buf []u8, flags MsgFlag) !int {
	r := C.recv(s.fd, buf.data, buf.len, flags)
	if r == -1 {
		return last_error()
	}
	return r
}

// recv_from receives a message from a connected socket and returns the number of bytes
// read and the remote peer address.
// See [recvfrom(3p)](https://man7.org/linux/man-pages/man3/recvfrom.3p.html) for details.
pub fn (s Socket) recv_from(mut buf []u8, flags MsgFlag) !(int, SocketAddr) {
	mut sock_addr_storage := voidptr(&SocketAddrStorage{})
	mut sock_addr_len := sizeof(SocketAddrStorage)
	r := C.recvfrom(s.fd, buf.data, buf.len, flags, sock_addr_storage, &sock_addr_len)
	if r == -1 {
		return last_error()
	}
	return r, unsafe { SocketAddr.from_ptr(sock_addr_storage, int(sock_addr_len))! }
}

// send sends a message on socket.
// See [send(3p)](https://man7.org/linux/man-pages/man3/send.3p.html) for details.
pub fn (s Socket) send(buf []u8, flags MsgFlag) !int {
	r := C.send(s.fd, buf.data, buf.len, flags)
	if r == -1 {
		return last_error()
	}
	return r
}

// send_to sends a message on socket using the dst socket address as destination
// instead of the socket peer address.
// See [sendto(3p)](https://man7.org/linux/man-pages/man3/sendto.3p.html) for details.
pub fn (s Socket) send_to(buf []u8, dst SocketAddr, flags MsgFlag) !int {
	r := C.sendto(s.fd, buf.data, buf.len, flags, dst.ptr(), dst.size())
	if r == -1 {
		return last_error()
	}
	return r
}

// shutdown shut downs socket send and receive operations.
// See [shutodwn(3p)](https://man7.org/linux/man-pages/man3/shutdown.3p.html) for details.
pub fn (s Socket) shutdown(how Shutdown) ! {
	if C.shutdown(s.fd, i32(how)) == -1 {
		return last_error()
	}
}

// close closes the socket.
// See [close(3p)](https://man7.org/linux/man-pages/man3/close.3p.html) for details.
pub fn (s Socket) close() ! {
	res := $if windows {
		C.closesocket(s.fd)
	} $else {
		C.close(s.fd)
	}
	if res == -1 {
		return last_error()
	}
}

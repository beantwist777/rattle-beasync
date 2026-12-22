# beasync

An async runtime for Rattle. The language has `async fn`, `Future`, and `Waker`; this package has what runs them:
tasks on worker threads, timers, TCP and UDP over epoll, channels, locks, and cancellation by drop.

## Example

```rust
use std::io;
use std::net::{Ipv4Addr, SocketAddr};
use std::time::Duration;

use beasync::net::{TcpListener, TcpStream};
use beasync::time::timeout;
use beasync::{block_on, Handle, Runtime};

async fn echo(handle: Handle, stream: TcpStream) -> io::Result<()> {
    let mut buffer = [0u8; 4096];
    while let Ok(count) = timeout(&handle, Duration::from_secs(30), stream.read(&mut buffer)).await {
        let count = count?;
        if count == 0 {
            break;
        }
        stream.write_all(&buffer[..count]).await?;
    }
    Ok(())
}

fn main() -> io::Result<()> {
    let runtime = Runtime::new()?;
    let handle = runtime.handle();
    let listener = TcpListener::bind(handle, SocketAddr::from((Ipv4Addr::LOCALHOST, 7007)))?;
    block_on(async {
        loop {
            let (stream, _peer) = listener.accept().await?;
            handle.spawn(echo(handle.clone(), stream));
        }
    })
}
```

## Three rules

- **No ambient runtime.** What needs a runtime takes its `Handle`: a spawn, a timer, a socket. Nothing is a global, so a
  signature shows what a function can reach, and two runtimes in one program never meet.
- **Dropping a future cancels it.** `JoinHandle::cancel`, `timeout`, `race`, and the end of a `Runtime` all do just that.
  Three calls lose something when they are dropped halfway, and their docs say what: `read_exact`, `write_all`, and the
  `send` of a channel.
- **`sync` and the combinators work on any executor.** They know only the `Waker` they are polled with, so they also
  connect tasks with plain threads, through `block_on`.

## API

**Tasks**

- `Runtime::new()`, `Runtime::with_workers(count)`: worker threads, a pool for blocking calls, and a reactor. Its drop
  cancels every task and waits until each is dropped.
- `Handle`: `spawn(future)` and `spawn_blocking(closure)`, both with a `JoinHandle`.
- `JoinHandle<T>`: awaiting it gives `Result<T, Cancelled>`. `cancel()`, `is_finished()`. Dropping it detaches the task.
- `block_on(future)`: runs a future on the calling thread, with no runtime.

**Combinators**

- `join(a, b)`, `join_all(futures)`: all results.
- `race(a, b)`: the first result, as `Either`; the other future is dropped.
- `yield_now()`: lets other tasks have a turn.

**`time`**

- `sleep(handle, duration)`, `sleep_until(handle, instant)`: never early, up to about a millisecond late.
- `timeout(handle, duration, future)`: `Result<T, Elapsed>`.
- `interval(handle, period)`: `tick()` keeps its beat, and leaves out ticks that were missed.

**`sync`**

- `channel::channel(capacity)`: a queue with many senders and many receivers. A sender waits while it is full.
- `oneshot::channel()`: one value, sent once.
- `Mutex`: a lock that may be held across an `await`.
- `Semaphore`: permits, handed out in the order of the calls.

**`net`**

- `TcpListener`, `TcpStream`, `UdpSocket`: every method takes `&self`, so one task can read while another writes.
- `resolve(handle, host, port)`: a name lookup, on a thread where it may block.

## What is proved

`bell check` of bell 0.3.0 accepts version 0.1.0 with the proof kit of Rattle `3237c14`. So Rattle has proved the crate free of
undefined behavior: no data race, no access out of bounds, and no use after free, whatever a safe caller does.

It has not proved that the crate does what its docs say, since no function states a contract yet. A deadlock, a lost wake, or a
panic would pass `bell check`. The test program looks for those. Every function is partial, so a `#[total]` caller can't call
them.

There is one `unsafe` block, in `src/descriptor.rt`, which takes ownership of a descriptor that Linux has just opened.

## Limits

- x86-64 Linux only, as Rattle itself.
- The workers share one queue behind one lock. That is fair and simple, but it is not a work-stealing scheduler, and it has
  not been measured under heavy load.
- A task that never awaits holds its worker. Use `yield_now` or `spawn_blocking`.
- A `Handle` doesn't keep its `Runtime` alive. After its end a spawn gives a cancelled task, and a timer or a socket never
  becomes ready.
- No files, no TLS, no signals, and no traits for generic byte streams yet. Files go through `spawn_blocking`.

## License

Apache License 2.0, see [LICENSE](LICENSE).

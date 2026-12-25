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

`bell check` of bell 0.7.0 accepts this package with the proof kit of Rattle `3237c14`. So Rattle has proved the crate free of
undefined behavior: no data race, no access out of bounds, and no use after free, whatever a safe caller does.

It has also proved what the contracts in `src` say. `specs` defines their words, and `proofs` holds the longer proofs.

- **Combinators.** `join` and `join_all` give the output of each future, in their order. `race`, `timeout`, and `block_on`
  give the output of the future they name. All of this is for futures that nobody has polled before.
- **`time`.** Each tick of an `interval` is due a whole number of periods after the one before it.
- **`sync`.** A value that could not be sent comes back. In the state behind each lock, turns are granted in the order of the
  calls, no permit lies free while someone waits, a channel gives its values in the order they came, and a `oneshot` gives its
  value once.
- **`net`.** `read` and `write` never report more bytes than the slice has. Socket addresses and epoll events have the bytes
  that Linux expects.
- **Tasks and timers.** A pool never counts more threads than its limit. A wake during a poll queues the task again. The reactor
  takes exactly the timers that are due, and waits until the next one.

Most of these steps are private functions on plain data, and `#[total]`: they end and never panic.

These are not proved. The test program looks for them:

- **No deadlock and no lost wake.** The contracts of `std` don't say whom a `Waker` wakes, and a plain `Mutex` or `Condvar` has
  no contract on what it holds or on the order of locks.
- **How the steps of several threads fit together,** such as that a permit one task gives back reaches the next. Each step under
  a lock is proved, and what holds of the state between two steps.
- **That a `sleep` is never early.** The comparison with the deadline is proved. But the clock's reading is an `io` clause, which
  no method of a trait can have, and so not `Future::poll`.
- **What a socket sends and receives.** `std` promises only the most bytes it can be.

Of the public functions, a `#[total]` caller can call `sleep_until`, `Runtime::handle`, `oneshot::channel`, `Mutex::new`,
`Semaphore::new`, `Semaphore::acquire`, and `Permit::forget`. The others lock, wake, or do IO, if only to print why they panic.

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

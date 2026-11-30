## 0.0.1

- init dlna-dart.

## 0.0.2

- support `reusePort` option.

## 0.0.3

- use xml 5.1.2.

## 0.0.4

- fix ios `joinMulticast` error.

## 0.0.5

- update dependencies.

## 0.0.6

- enhance class name
- add more dlna method

## 0.0.7

- add `title` param in set play url

## 0.0.8

- add play type param in set play url

## 0.0.9

- add device active time
- update dependencies (deprecated)

## 0.1.0

- downgrade dependencies

## 0.1.1

- close SSDP client socket on stop

## 0.1.2

- devices stream is broadcast
- dispose inactive devices
- handle SSDP byebye
- escape DIDL metadata

## 0.1.3

- join urn-like controlURL paths
- close SOAP sockets after each request
- retry a dropped connection
- stop duplicate position polls
- ignore SSDP socket errors

## 0.1.4

- send M-SEARCH from each IPv4 interface so discovery still works when the default route is a VPN
- stop tracking `pubspec.lock`

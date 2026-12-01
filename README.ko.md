<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./images/icon-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="./images/icon-light.png">
    <img alt="ThruRNDIS 앱 아이콘" src="./images/icon-light.png" width="128">
  </picture>
</p>

<h1 align="center">ThruRNDIS</h1>
<p align="center">RNDIS 테더링을 macOS로</p>

<p align="center">
  <a href="https://github.com/Afcoo/ThruRNDIS/releases/latest"><img src="https://img.shields.io/github/v/release/Afcoo/ThruRNDIS?display_name=tag&label=release&logo=github&style=flat" alt="최신 버전"></a>
  <a href="https://github.com/Afcoo/ThruRNDIS/stargazers"><img src="https://img.shields.io/github/stars/Afcoo/ThruRNDIS?style=social" alt="GitHub stars"></a>
  <a href="https://github.com/Afcoo/ThruRNDIS/releases"><img src="https://img.shields.io/github/downloads/Afcoo/ThruRNDIS/total?label=downloads&style=flat" alt="다운로드 수"></a>
  <a href="./LICENSE.txt"><img src="https://img.shields.io/github/license/Afcoo/ThruRNDIS?style=flat" alt="라이선스"></a>
  <a href="#요구-사항"><img src="https://img.shields.io/badge/macOS-27%2B-000000?logo=apple&logoColor=white&style=flat" alt="지원 macOS: 27 이상"></a>
</p>

<p align="center">
  <a href="./README.md">English</a> | <a href="./README.ko.md">한국어</a>
</p>

## 소개

ThruRNDIS는 macOS에서 안드로이드의 RNDIS 방식 USB 테더링을 사용할 수 있게 해 주는 Virtualization Framework 기반 Swift 앱입니다.

## 요구 사항

- macOS 27 이상
- Privileged Helper 승인

## 설치 방법

### GitHub Releases

[최신 ThruRNDIS 릴리스](https://github.com/Afcoo/ThruRNDIS/releases/latest)

### Homebrew

```sh
brew install --cask afcoo/tap/thrurndis
```

## 사용 방법

1. **VM Assets 설치:** 온보딩 또는 설정에서 최신 호환 VM Assets를 설치합니다.
2. **USB 장치 패스스루:** 메뉴 막대의 **가상 머신 액세서리**에서 USB 장치를 **ThruRNDIS**로 전달합니다.

   ![가상 머신 액세서리에서 USB 장치를 ThruRNDIS로 전달하는 과정](./images/accessory-access-onboarding.gif)

3. **(선택 사항) IPv4 라우팅과 포트 포워딩.** 기존 기본 경로와 DNS를 유지하려면 라우팅이 중지된 상태에서 **설정 → 네트워크 라우팅 → 지정 대역만**을 선택합니다. IPv4 네트워크는 `10.10.0.0/24, 172.16.1.0/24`처럼 쉼표로 구분합니다. 기본 경로 모드에서는 게스트를 라우터와 DNS로 사용합니다. TCP/UDP 포트 포워딩은 기기를 연결하기 전에 **설정 → 기타 기능**에서 설정합니다.

   ![지정 대역만 모드에서 IPv4 네트워크 두 개를 입력한 화면](./images/selected-subnet-routing-ko.png)

4. **(선택 사항) 연결 후 스크립트 실행.** **설정 → 기타 기능 → 연결 후 스크립트 실행**을 켜고, 실행 시점으로 USB 장치 연결 또는 네트워크 라우팅 시작을 선택한 뒤 셸 명령을 입력합니다. 스크립트는 이 Mac에서 사용자 권한으로 `/bin/sh`를 통해 실행되며, 선택한 연결이 끝나면 스크립트의 프로세스 그룹도 종료됩니다.

   ![실행 시점을 네트워크 라우팅 시작으로 선택한 기타 기능 설정 화면](./images/connection-script-settings-ko.png)

5. **USB 기기 연결 확인:** USB 기기 연결 팝업에서 연결을 승인합니다.

## 작동 원리

> [!WARNING]
> 0.4.0 버전 이상부터는 WireGuard 연결을 사용하지 않습니다.

```text
[macOS]
IPv4 routes
→ Ethernet Bond
→ feth0 (Bond member) ↔ feth1 (VZNAT bridge member)
  ⌃
  │ VZNAT bridge
  ⌄
[Linux VM]
eth0
→ IPv4 forwarding + nftables masquerade
→ usb0
  ⌃
  │ USB passthrough
  ⌄
[RNDIS Device]
```

*참조: [`Virtualization Framework: VZUSBPassthroughDevice`](https://developer.apple.com/documentation/virtualization/vzusbpassthroughdevice)*

ThruRNDIS는 경량 Linux VM을 실행하고 macOS에 연결된 RNDIS 장치를 USB passthrough로 VM에 전달합니다.

ThruRNDIS의 네트워크 헬퍼는 Ethernet Bond와 feth pair를 구성하고 feth peer를 VM의 VZNAT bridge에 연결하여 macOS의 IPv4 트래픽이 VM으로 라우팅되도록 합니다. VM은 이 트래픽을 전달하고 NAT masquerade를 적용해 USB RNDIS 인터페이스로 내보냅니다.

TCP/UDP 포트 포워딩은 Linux VM의 nftables DNAT/SNAT 규칙으로 처리하며, 일치하는 RNDIS 트래픽을 목적지 포트 변경 없이 macOS로 전달합니다.

<details>
<summary><em>(Legacy) 버전 v0.4.0 이전</em></summary>

```text
ThruRNDIS WireGuard Network System Extension
-> VZNAT guest endpoint UDP/<ListenPort>
-> Linux VM wg0
-> nftables masquerade
-> Linux VM usb0
-> RNDIS USB tethering device
```

*참조: [`Virtualization Framework: VZUSBPassthroughDevice`](https://developer.apple.com/documentation/virtualization/vzusbpassthroughdevice)*

ThruRNDIS는 경량 Linux VM을 실행하고 macOS에 연결된 RNDIS 장치를 USB passthrough로 VM에 전달합니다.

macOS와 VM은 VZNAT을 통해 WireGuard 터널로 연결되며, VM은 WireGuard를 통해 전달된 macOS의 트래픽을 인식된 RNDIS 장치에 전달합니다.

ThruRNDIS는 VZNAT을 통한 WireGuard 터널 연결을 위해 [`변형된 wireguard-apple 포크`](https://github.com/Afcoo/wireguard-apple/tree/thrurndis-vznat-bind)를 사용합니다.

</details>

## 라이선스

ThruRNDIS 소스 코드는 [MIT License](./LICENSE.txt)에 따라 배포됩니다.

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

3. **USB 기기 연결 확인:** USB 기기 연결 팝업에서 연결을 승인합니다. 메뉴 막대 아이콘 → USB 연결이나 설정 → USB 기기에서도 기기를 선택하여 연결할 수 있습니다.

## 선택 기능

- **IPv4 지정 대역만 라우팅**

  **설정 → 네트워크 라우팅 → IPv4 라우팅 모드**에서 **지정 대역만**을 선택하세요. 설정한 IPv4 대역만 ThruRNDIS를 경유합니다.

- **TCP/UDP 포트 포워딩**

  **설정 → 기타 기능**에서 포트포워딩을 활성화하고 포트를 지정하세요. 이 기능을 활성화하면 RNDIS 장치를 통해 지정 포트로 들어온 TCP/UDP 트래픽을 Mac의 같은 포트로 전달하며, Mac의 응답은 원래 송신자의 IP 주소와 포트로 돌아갑니다.

  ```text
  Mac 서비스 ↔ ThruRNDIS 네트워크 ↔ VZNAT 브리지 ↔ VM usb0 ↔ RNDIS 장치
  ```

  *Mac에서 VM 게이트웨이의 포트로 시작한 새 연결을 RNDIS 장치의 같은 포트로 전달하는 기능은 추후 추가될 예정입니다.*

- **연결 후 스크립트 실행**

  **설정 → 기타 기능**에서 **연결 후 스크립트 실행**을 활성화하고, ThruRNDIS 연결 후 실행시킬 셀 명령을 입력하세요. 실행시점은 USB 장치가 연결될 때 또는 네트워크 라우팅이 시작될 때로 고를 수 있습니다. 스크립트는 이 Mac에서 사용자 권한으로 `/bin/sh`를 통해 실행됩니다.

## 작동 원리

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

## 라이선스

ThruRNDIS 소스 코드는 [MIT License](./LICENSE.txt)에 따라 배포됩니다.

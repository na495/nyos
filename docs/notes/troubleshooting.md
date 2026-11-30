# 🔧 트러블슈팅

### Error: internal_relocation (type: OFFSET_IMM) not fixed up
- **원인 :** LDR PC, <라벨> 명령어에서 참조하는 핸들러 주소 라벨에 오타 발생 -> 어셈블러가 대상 심볼의 PC 상대 오프셋(OFFSET_IMM)을 계산하지 못함
- **해결 :** 명령어에서 호출하는 라벨명과 하단 .word로 선언된 변수 라벨명 오류 정정, 누락된 핸들러 주소 변수 추가
- **관련 :** [[4장. 부팅하기](04-booting.md)


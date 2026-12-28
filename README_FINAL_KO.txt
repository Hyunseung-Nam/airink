AIRINK — 작업자의 필기 의도를 예측하는 비접촉 입력 보조 시스템
EE362 Project 2 / 남현승

[구성]
DE2 (Cyclone II EP2C35) + HUSKYLENS + Windows PC. 숫자 0~3 단일 획.
HUSKYLENS UART 9600, PC UART 115200, FPGA CLOCK_50 (50 MHz).
PC 전처리: 적응형 고정소수점 Kalman gain schedule (샘플 인덱스 단위), 18점 리샘플링, 36 좌표 성분 + 12 기하학 특징, 48 offset-binary INT8 바이트. 좌표 0.75배, 기하학 1배 고정 휴리스틱. 신경망 아님.
FPGA: RV32I 순차 L1 및 4-way L1 가속기, MMIO 제어, 최소 거리 템플릿 인덱스와 사이클 반환.
GUI: 입력 중 파란색, Finish 후 보라색 350ms 보정 애니메이션, 조건부 초록 점선 250ms 등장. 후보 승인 시 원본 학습 데이터 보존. 보정과 자동 완성은 PC에서 실행.

[정제된 제출 모델]
31개 필기 (0:11, 1:9, 2:6, 3:5), 124개 템플릿, ROM 5952바이트. 사용자 제공 데이터에서 의심 라벨 3개와 정확 중복 1개 제외. 실제 의도 확인되지 않은 의심 라벨은 별도 제외 기록 참고.
동일 31개 데이터 stroke-level LOOCV: 기존 L1 17/31, 15/31, 22/31, 21/31; 최종 18/31, 17/31, 21/31, 26/31 (입력 좌표 수 40,60,80,100%). 평균 60.48% -> 66.13%, 완성 67.74% -> 83.87%. 휴리스틱 설계에 활용한 데이터이며 독립 검증이 아님.
completion gate 통계 15/24,11/16,12/15,1/2는 정렬 전 후보의 정답 라벨 비율이며 자동 완성 획의 정확도나 사용자 절감률이 아님.
기계어 기능 검증: 35개 입력(31개 실제 필기 + 4개 난수 벡터) 양쪽 경로 기준 모델 일치. MMIO 기능 모델에서는 가속기 대기시간을 모델링하지 않음.
실제 FPGA 이전 ROM(당시 GUI 저장 35개): 186090 vs 6027 cycles, 3.722 vs 0.121 ms, 30.88x, 동일 인덱스 및 기준 PASS. 제출용 정제 ROM의 재합성/실측 증거는 미확보. RTL 시뮬레이션 및 UVM 최종 검증 미완료. 사용자 입력 시간/손 이동 거리 감소는 목표이며 실증하지 않음.

[설치 / 실행]
압축 해제 후 AIRINK_Final 폴더에서 PowerShell 실행. pyserial 필요 (python -m pip install pyserial).
python tools/build_airink.py
python tools/verify_firmware.py
& "C:\altera\13.0sp1\quartus\bin64\quartus_sh.exe" --flow compile airink_de2
# 성공한 경우에만 다음 실행
$cpf = "C:\altera\13.0sp1\quartus\bin64\quartus_cpf.exe"
$loader = "C:\Users\USER\Documents\Codex\2026-12-05\new-chat-2\jtag-tools\ucrt64\bin\openFPGALoader.exe"
& $cpf -c -q 6.0MHz -g 3.3 -n p .\output_files\airink_de2.sof .\output_files\airink_de2.svf
& $loader -c usb-blaster .\output_files\airink_de2.svf
# KEY0 reset. 기존 GUI 종료.
python tools/airink_gui_final.py

COM5 연결 > Start stroke > 숫자 일부 또는 전체 필기 > Finish / predict > 후보 확인 및 FPGA 비교. 후보 없으면 그대로 사용. Accept autocomplete는 사용자가 후보를 승인할 때만 사용.
학습: Target label 선택 후 실제 숫자를 끝까지 쓰고 Save labeled sample. 중단 또는 자동 완성 적용 데이터는 저장하지 않음. 추가 데이터 반영 시 ROM 및 펌웨어 재생성, 재합성, FPGA 다운로드 필요.
RTL 테스트: bash tools/run_hdl_tests.sh (Icarus Verilog 설치 환경; -g2001 전체 DE2 elaboration 및 추론 테스트). 제출 모델과 함께 테스트 벡터를 갱신했으나 실행 미검증. 모델 재학습 시 고정 테스트 벡터 재생성 필요.

[Verilog-2001 정리본]
Quartus 프로젝트 및 최상위 모듈: airink_de2 (airink_de2.qpf / .qsf / .sdc).
합성 RTL은 모두 .v, ROM/템플릿 개수 헤더는 .vh, 테스트벤치도 .v.
SYSTEMVERILOG_FILE 대신 VERILOG_FILE 지정. $clog2 대신 Verilog-2001 상수 함수 사용.
기존 핀 배치, UART 바이트 순서, 모델과 펌웨어의 연산 기능 유지.
사용하지 않는 이전 프로젝트 핀은 reserved 이름으로 변경했으며 출력은 기존처럼 0으로 고정.
PC 통신 모듈: tools/airink_uart.py. GUI 실행 명령은 동일.
기존 SOF/SVF 파일과 이름이 다르므로 이 정리본을 사용하려면 airink_de2로 새로 컴파일/다운로드 필요.
이 정리본에 대한 Quartus 합성 및 실제 FPGA 재검증은 아직 수행하지 않음.

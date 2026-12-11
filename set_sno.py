# -*- coding: utf-8 -*-
# Смена СНО по умолчанию (параметр 50) на ОСН=1 с контрольной проверкой.
# Запускается install_atol.ps1 после установки драйвера. Отдельно: python set_sno.py [значение]
import sys, os

NEW_VALUE = int(sys.argv[1]) if len(sys.argv) > 1 else 1  # по умолчанию 1 = ОСН

TAX = {0: "Не выбрана", 1: "Общая (ОСН)", 2: "Упрощенная доход (УСН)",
       4: "Упрощенная доход минус расход", 16: "ЕСН", 32: "Патентная (ПСН)"}

LANG_DIR = r"C:\Program Files\ATOL\Drivers10\KKT\langs\python"
BIN_DIR = r"C:\Program Files\ATOL\Drivers10\KKT\bin"
sys.path.insert(0, LANG_DIR)
os.add_dll_directory(BIN_DIR)
os.chdir(BIN_DIR)

from libfptr10 import IFptr

def read_tax(fptr):
    fptr.setParam(fptr.LIBFPTR_PARAM_SETTING_ID, 50)
    fptr.readDeviceSetting()
    return fptr.getParamInt(fptr.LIBFPTR_PARAM_SETTING_VALUE)

fptr = IFptr()
try:
    fptr.setSettings({"Model": "0", "Port": "0"})
    fptr.open()
    if not fptr.isOpened():
        print("SNO-ERROR: ККТ не подключена:", fptr.errorCode(), fptr.errorDescription())
        sys.exit(2)

    # Без фискального накопителя смена СНО неприменима — пропускаем
    if not fptr.getParamBool(fptr.LIBFPTR_PARAM_FN_PRESENT):
        print("SNO-SKIP: в ККТ нет фискального накопителя, смена СНО не требуется")
        sys.exit(0)

    old = read_tax(fptr)
    print("SNO: было {} ({})".format(old, TAX.get(old, "?")))
    if old == NEW_VALUE:
        print("SNO: уже установлено нужное значение, изменение не требуется")
        sys.exit(0)

    fptr.setParam(fptr.LIBFPTR_PARAM_SETTING_ID, 50)
    fptr.setParam(fptr.LIBFPTR_PARAM_SETTING_VALUE, NEW_VALUE)
    if fptr.writeDeviceSetting() != 0:
        print("SNO-ERROR: не удалось записать:", fptr.errorCode(), fptr.errorDescription())
        sys.exit(2)
    fptr.commitSettings()

    fptr.close()
    fptr.open()  # перечитываем из ККТ после переподключения
    new = read_tax(fptr)
    print("SNO: стало {} ({})".format(new, TAX.get(new, "?")))
    sys.exit(0 if new == NEW_VALUE else 2)
finally:
    fptr.close()

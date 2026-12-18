package com.pandora.log.common;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

import javax.xml.stream.XMLInputFactory;
import javax.xml.stream.XMLStreamConstants;
import javax.xml.stream.XMLStreamException;
import javax.xml.stream.XMLStreamReader;

/**
 * 无第三方依赖的 XLSX 读取器，只解析第一个工作表为文本矩阵，满足商城订单导入的最小需要。
 * 只读取单元格 id 与值，不解析公式、样式和批注。
 */
public final class XlsxReader {

    private static final int MAX_ROWS = 5000;
    private static final int MAX_COLUMNS = 64;

    private XlsxReader() {
    }

    public record Row(int number, List<String> cells) {
        public String cell(int index) {
            return index >= 0 && index < cells.size() ? cells.get(index) : "";
        }
    }

    public static List<Row> readFirstSheet(byte[] content) {
        byte[] shared = null;
        byte[] sheet = null;
        String sheetName = null;
        try (ZipInputStream zip = new ZipInputStream(new ByteArrayInputStream(content))) {
            ZipEntry entry;
            while ((entry = zip.getNextEntry()) != null) {
                String name = entry.getName();
                if ("xl/sharedStrings.xml".equals(name)) {
                    shared = zip.readAllBytes();
                } else if (name.matches("xl/worksheets/sheet\\d+\\.xml")) {
                    if (sheetName == null || name.compareTo(sheetName) < 0) {
                        sheetName = name;
                        sheet = zip.readAllBytes();
                    }
                }
            }
        } catch (IOException exception) {
            throw new BusinessException(ErrorCode.VALIDATION_FAILED, "Excel 文件无法读取");
        }
        if (sheet == null) throw new BusinessException(ErrorCode.VALIDATION_FAILED, "Excel 缺少工作表内容");
        List<String> strings = shared == null ? List.of() : readSharedStrings(shared);
        return readSheet(sheet, strings);
    }

    private static List<String> readSharedStrings(byte[] content) {
        List<String> values = new ArrayList<>();
        StringBuilder current = null;
        XMLStreamReader reader = open(content);
        try {
            while (reader.hasNext()) {
                int event = reader.next();
                if (event == XMLStreamConstants.START_ELEMENT) {
                    String local = reader.getLocalName();
                    if ("si".equals(local)) {
                        current = new StringBuilder();
                    } else if ("t".equals(local) && current != null) {
                        current.append(reader.getElementText());
                    }
                } else if (event == XMLStreamConstants.END_ELEMENT
                        && "si".equals(reader.getLocalName()) && current != null) {
                    values.add(current.toString());
                    current = null;
                }
            }
        } catch (XMLStreamException exception) {
            throw new BusinessException(ErrorCode.VALIDATION_FAILED, "Excel 共享字符串解析失败");
        } finally {
            close(reader);
        }
        return values;
    }

    private static List<Row> readSheet(byte[] content, List<String> strings) {
        List<Row> rows = new ArrayList<>();
        XMLStreamReader reader = open(content);
        try {
            int rowNumber = 0;
            int maxSeen = 0;
            List<String> cells = null;
            int cellColumn = -1;
            String cellType = null;
            StringBuilder cellValue = null;
            while (reader.hasNext()) {
                int event = reader.next();
                if (event == XMLStreamConstants.START_ELEMENT) {
                    switch (reader.getLocalName()) {
                        case "row" -> {
                            String reference = attribute(reader, "r");
                            int parsed = parseRowNumber(reference);
                            rowNumber = parsed > 0 ? parsed : rowNumber + 1;
                            cells = new ArrayList<>();
                            cellColumn = -1;
                        }
                        case "c" -> {
                            if (cells != null) {
                                cellType = attribute(reader, "t");
                                cellColumn = Math.min(columnIndex(attribute(reader, "r"), cells.size()),
                                        MAX_COLUMNS - 1);
                                cellValue = new StringBuilder();
                            }
                        }
                        case "v", "t" -> {
                            if (cellValue != null) cellValue.append(reader.getElementText());
                        }
                        default -> {
                        }
                    }
                } else if (event == XMLStreamConstants.END_ELEMENT) {
                    switch (reader.getLocalName()) {
                        case "c" -> {
                            if (cells != null && cellColumn >= 0) {
                                while (cells.size() <= cellColumn) cells.add("");
                                cells.set(cellColumn, resolve(cellType,
                                        cellValue == null ? "" : cellValue.toString(), strings));
                            }
                            cellColumn = -1;
                            cellValue = null;
                            cellType = null;
                        }
                        case "row" -> {
                            if (cells != null) {
                                while (cells.size() < maxSeen) cells.add("");
                                maxSeen = Math.max(maxSeen, cells.size());
                                rows.add(new Row(rowNumber, cells));
                                cells = null;
                            }
                            if (rows.size() >= MAX_ROWS) return rows;
                        }
                        default -> {
                        }
                    }
                }
            }
        } catch (XMLStreamException exception) {
            throw new BusinessException(ErrorCode.VALIDATION_FAILED, "Excel 工作表解析失败");
        } finally {
            close(reader);
        }
        return rows;
    }

    private static String resolve(String type, String raw, List<String> strings) {
        if (type == null) return raw.trim();
        return switch (type) {
            case "s" -> {
                try {
                    int index = Integer.parseInt(raw.trim());
                    yield index >= 0 && index < strings.size() ? strings.get(index).trim() : "";
                } catch (NumberFormatException exception) {
                    yield "";
                }
            }
            case "b" -> "1".equals(raw.trim()) ? "TRUE" : "FALSE";
            case "e" -> "";
            default -> raw.trim();
        };
    }

    private static int columnIndex(String reference, int fallback) {
        if (reference == null || reference.isEmpty()) return fallback;
        int index = 0;
        int letters = 0;
        for (int i = 0; i < reference.length(); i++) {
            char value = reference.charAt(i);
            if (value >= 'A' && value <= 'Z') {
                index = index * 26 + (value - 'A' + 1);
                letters++;
            } else if (value >= 'a' && value <= 'z') {
                index = index * 26 + (value - 'a' + 1);
                letters++;
            } else {
                break;
            }
        }
        return letters == 0 ? fallback : index - 1;
    }

    private static int parseRowNumber(String reference) {
        if (reference == null) return 0;
        int index = 0;
        while (index < reference.length() && Character.isLetter(reference.charAt(index))) index++;
        try {
            return Integer.parseInt(reference.substring(index));
        } catch (NumberFormatException exception) {
            return 0;
        }
    }

    private static String attribute(XMLStreamReader reader, String name) {
        for (int i = 0; i < reader.getAttributeCount(); i++) {
            if (name.equals(reader.getAttributeLocalName(i))) return reader.getAttributeValue(i);
        }
        return null;
    }

    private static XMLStreamReader open(byte[] content) {
        try {
            XMLInputFactory factory = XMLInputFactory.newInstance();
            factory.setProperty(XMLInputFactory.SUPPORT_DTD, false);
            factory.setProperty(XMLInputFactory.IS_SUPPORTING_EXTERNAL_ENTITIES, false);
            return factory.createXMLStreamReader(new ByteArrayInputStream(content));
        } catch (XMLStreamException exception) {
            throw new BusinessException(ErrorCode.VALIDATION_FAILED, "Excel 内容不是有效的 XML");
        }
    }

    private static void close(XMLStreamReader reader) {
        try {
            reader.close();
        } catch (XMLStreamException ignored) {
            // 解析结束后的关闭失败不影响已读取的数据。
        }
    }
}

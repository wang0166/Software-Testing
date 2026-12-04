package com.pandora.log.controller;

import java.util.List;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.http.ResponseEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;

import com.pandora.log.common.ApiResponse;
import com.pandora.log.common.PageResult;
import com.pandora.log.dto.CrmDtos.ActivityDto;
import com.pandora.log.dto.CrmDtos.CreateEmployeeArchiveRequest;
import com.pandora.log.dto.CrmDtos.EmployeeArchiveDto;
import com.pandora.log.dto.CrmDtos.ContractFileDto;
import com.pandora.log.service.HrService;

@RestController
@RequestMapping("/api/hr")
public class HrController {
    private final HrService service;

    public HrController(HrService service) {
        this.service = service;
    }

    @GetMapping("/employees")
    public ApiResponse<PageResult<EmployeeArchiveDto>> employees(
            @RequestParam(required = false) String keyword,
            @RequestParam(required = false) Long departmentId,
            @RequestParam(required = false) String role,
            @RequestParam(required = false) Integer contractExpiringDays,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.employees(keyword, departmentId, role,
                contractExpiringDays, page, size));
    }

    @PostMapping("/employees")
    public ApiResponse<EmployeeArchiveDto> createEmployee(
            @RequestBody CreateEmployeeArchiveRequest request) {
        return ApiResponse.success(service.createEmployee(request));
    }

    @GetMapping("/employees/{id}/activities")
    public ApiResponse<List<ActivityDto>> activities(@PathVariable Long id) {
        return ApiResponse.success(service.employeeActivities(id));
    }

    @GetMapping("/employees/{id}/contracts")
    public ApiResponse<PageResult<ContractFileDto>> contracts(@PathVariable Long id,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.contracts(id, page, size));
    }

    @PostMapping(value = "/employees/{id}/contracts", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ApiResponse<ContractFileDto> uploadContract(@PathVariable Long id,
            @RequestPart("file") MultipartFile file) {
        return ApiResponse.success(service.uploadContract(id, file));
    }

    @GetMapping("/employees/{id}/contracts/{fileId}/content")
    public ResponseEntity<byte[]> contractContent(@PathVariable Long id, @PathVariable Long fileId) {
        HrService.ContractContent file = service.contractContent(id, fileId);
        return ResponseEntity.ok().header(HttpHeaders.CONTENT_DISPOSITION,
                "inline; filename=\"contract-" + fileId + "\"")
                .contentType(MediaType.parseMediaType(file.contentType())).body(file.bytes());
    }
}

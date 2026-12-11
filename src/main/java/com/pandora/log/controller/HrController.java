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
import com.pandora.log.service.HrService.ContractReviewRequest;
import com.pandora.log.service.ContractLinkSigner;

@RestController
@RequestMapping("/api/hr")
public class HrController {
    private final HrService service;
    private final ContractLinkSigner links;

    public HrController(HrService service, ContractLinkSigner links) {
        this.service = service;
        this.links = links;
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

    @GetMapping("/contracts/pending")
    public ApiResponse<PageResult<ContractFileDto>> pendingContracts(
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.pendingContracts(page, size));
    }

    @PostMapping("/employees/{id}/contracts/{fileId}/review")
    public ApiResponse<ContractFileDto> reviewContract(@PathVariable Long id,
            @PathVariable Long fileId, @RequestBody ContractReviewRequest request) {
        return ApiResponse.success(service.reviewContract(id, fileId, request));
    }

    @GetMapping("/employees/{id}/contracts/{fileId}/content")
    public ResponseEntity<byte[]> contractContent(@PathVariable Long id, @PathVariable Long fileId) {
        HrService.ContractContent file = service.contractContent(id, fileId);
        return ResponseEntity.ok().header(HttpHeaders.CONTENT_DISPOSITION,
                "inline; filename=\"contract-" + fileId + "\"")
                .contentType(MediaType.parseMediaType(file.contentType())).body(file.bytes());
    }

    @GetMapping("/contract-links/{employeeId}/{fileId}")
    public ResponseEntity<byte[]> signedContractContent(@PathVariable Long employeeId,
            @PathVariable Long fileId, @RequestParam Long u, @RequestParam Integer v,
            @RequestParam Long e, @RequestParam String sig) {
        var user = links.verify(employeeId, fileId, u, v, e, sig);
        HrService.ContractContent file = service.contractContentForUser(employeeId, fileId, user);
        return ResponseEntity.ok().header(HttpHeaders.CONTENT_DISPOSITION,
                "inline; filename=\"contract-" + fileId + "\"")
                .header(HttpHeaders.CACHE_CONTROL, "private, no-store")
                .contentType(MediaType.parseMediaType(file.contentType())).body(file.bytes());
    }
}

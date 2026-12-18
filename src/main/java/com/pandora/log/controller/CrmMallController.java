package com.pandora.log.controller;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import com.pandora.log.common.ApiResponse;
import com.pandora.log.common.PageResult;
import com.pandora.log.dto.CrmDtos.CandidateDto;
import com.pandora.log.dto.CrmDtos.ImportBatchDto;
import com.pandora.log.dto.CrmDtos.ImportCommitRequest;
import com.pandora.log.dto.CrmDtos.ImportRowCandidateDto;
import com.pandora.log.dto.CrmDtos.ImportRowDto;
import com.pandora.log.dto.CrmDtos.ImportRowLinkRequest;
import com.pandora.log.dto.CrmDtos.MallMemberDto;
import com.pandora.log.dto.CrmDtos.MallOrderLinkRequest;
import com.pandora.log.dto.CrmDtos.MallOrderRowDto;
import com.pandora.log.service.CrmMallService;

@RestController
@RequestMapping("/api/crm")
public class CrmMallController {
    private final CrmMallService service;

    public CrmMallController(CrmMallService service) {
        this.service = service;
    }

    @GetMapping("/mall-members")
    public ApiResponse<PageResult<MallMemberDto>> members(@RequestParam(required = false) String keyword,
            @RequestParam(required = false) String linked,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.members(keyword, linked, page, size));
    }

    @GetMapping("/mall-orders")
    public ApiResponse<PageResult<MallOrderRowDto>> orders(@RequestParam(required = false) String keyword,
            @RequestParam(required = false) String linked,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.orders(keyword, linked, page, size));
    }

    @GetMapping("/mall-orders/{orderId}/candidates")
    public ApiResponse<PageResult<CandidateDto>> orderCandidates(@PathVariable Long orderId,
            @RequestParam(required = false) String keyword,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.orderCandidates(orderId, keyword, page, size));
    }

    @PutMapping("/mall-orders/{orderId}/customer")
    public ApiResponse<MallOrderRowDto> linkOrder(@PathVariable Long orderId,
            @RequestBody MallOrderLinkRequest request) {
        return ApiResponse.success(service.linkOrder(orderId, request));
    }

    @GetMapping("/mall-imports")
    public ApiResponse<PageResult<ImportBatchDto>> batches(@RequestParam(required = false) String keyword,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.batches(keyword, page, size));
    }

    @PostMapping("/mall-imports")
    public ApiResponse<ImportBatchDto> upload(@RequestPart("file") MultipartFile file) {
        return ApiResponse.success(service.upload(file));
    }

    @GetMapping("/mall-imports/{batchId}")
    public ApiResponse<ImportBatchDto> batch(@PathVariable Long batchId) {
        return ApiResponse.success(service.batch(batchId));
    }

    @GetMapping("/mall-imports/{batchId}/rows")
    public ApiResponse<PageResult<ImportRowDto>> rows(@PathVariable Long batchId,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.rows(batchId, status, page, size));
    }

    @GetMapping("/mall-imports/{batchId}/rows/{rowId}/candidates")
    public ApiResponse<PageResult<ImportRowCandidateDto>> rowCandidates(@PathVariable Long batchId,
            @PathVariable Long rowId, @RequestParam(required = false) String keyword,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.rowCandidates(batchId, rowId, keyword, page, size));
    }

    @PutMapping("/mall-imports/{batchId}/rows/{rowId}/customer")
    public ApiResponse<ImportBatchDto> linkRow(@PathVariable Long batchId, @PathVariable Long rowId,
            @RequestBody ImportRowLinkRequest request) {
        return ApiResponse.success(service.linkRow(batchId, rowId, request));
    }

    @PostMapping("/mall-imports/{batchId}/commit")
    public ApiResponse<ImportBatchDto> commit(@PathVariable Long batchId,
            @RequestBody ImportCommitRequest request) {
        return ApiResponse.success(service.commit(batchId, request));
    }
}
